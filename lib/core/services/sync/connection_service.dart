import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import '../../config/app_config.dart';
import '../database_service.dart';
import 'connectivity_monitor.dart';

class ConnectionService implements ConnectionStatusSource {
  static final ConnectionService _instance = ConnectionService._internal();

  factory ConnectionService({
    Connectivity? connectivity,
    HttpClient? httpClient,
    String? baseUrl,
  }) {
    if (baseUrl != null && baseUrl.trim().isNotEmpty) {
      _instance._overrideBaseUrl = baseUrl.trim();
      _instance._baseUrl = baseUrl.trim();
    }
    return _instance;
  }

  ConnectionService._internal()
      : _connectivity = Connectivity(),
        _http = HttpClient();

  final Connectivity _connectivity;
  final HttpClient _http;
  String? _overrideBaseUrl;
  String _baseUrl = 'http://127.0.0.1:8000';
  String get baseUrl => _baseUrl;

  bool _isOnline = false;
  bool get isOnline => _isOnline;

  bool _backendRequired = false;

  /// True only when a GM server URL was explicitly configured (environment
  /// file or saved setting). A standalone install keeps the 127.0.0.1 probe
  /// target as a default, but nothing is expected to answer there, so the dot
  /// must not report the app as offline.
  @override
  bool get backendRequired => _backendRequired;

  // These controllers are re-created by [initialize] because the sync engine
  // pauses and resumes around sign-in/sign-out. A permanently closed broadcast
  // controller silently swallows every later connectivity change, which used
  // to stop sync recovery until the app was restarted.
  StreamController<bool> _statusController = StreamController<bool>.broadcast();
  Stream<bool> get onStatusChanged => _statusController.stream;

  // Internet access and GM-backend reachability are tracked separately:
  // a reachable LAN backend says nothing about internet access, and a working
  // internet connection says nothing about the GM server.
  StreamController<NetworkStatus> _networkStatusController =
      StreamController<NetworkStatus>.broadcast();
  ConnectivityMonitor? _monitor;
  bool _disposed = false;
  StreamSubscription<NetworkStatus>? _monitorSub;

  /// Public endpoints used only to prove real internet access (HTTP 204
  /// probes). An active Wi-Fi/mobile interface is never enough on its own.
  static const List<String> _internetProbeUrls = [
    'https://connectivitycheck.gstatic.com/generate_204',
    'https://clients3.google.com/generate_204',
  ];

  NetworkStatus _networkStatus = NetworkStatus.unknown;

  /// Three-way status used by the connection indicator.
  @override
  NetworkStatus get networkStatus => _networkStatus;
  @override
  Stream<NetworkStatus> get networkStatusChanges =>
      _networkStatusController.stream;
  bool get internetAvailable => _monitor?.internetAvailable ?? false;

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _pingTimer;
  Timer? _onlineDebounce;

  Future<void> initialize({String? customBaseUrl}) async {
    _disposed = false;
    if (_statusController.isClosed) {
      _statusController = StreamController<bool>.broadcast();
    }
    if (_networkStatusController.isClosed) {
      _networkStatusController =
          StreamController<NetworkStatus>.broadcast();
    }
    if (customBaseUrl != null && customBaseUrl.trim().isNotEmpty) {
      _overrideBaseUrl = customBaseUrl.trim();
    }
    // Always clear stale in-memory cache so platform detection runs fresh.
    AppConfig.clearCache();
    _baseUrl = _overrideBaseUrl ?? await AppConfig.apiBaseUrl;
    debugPrint('[ConnectionService] Active API Base URL: $_baseUrl');

    _backendRequired =
        _overrideBaseUrl != null && _overrideBaseUrl!.trim().isNotEmpty;
    if (!_backendRequired) {
      final envUrl = dotenv.env['API_BASE_URL'];
      _backendRequired = envUrl != null && envUrl.trim().isNotEmpty;
    }
    if (!_backendRequired) {
      try {
        final saved = await DatabaseService().getSetting('api_base_url');
        _backendRequired = saved != null && saved.trim().isNotEmpty;
      } catch (_) {}
    }
    debugPrint(
        '[ConnectionService] GM backend configured for this install: $_backendRequired');

    _monitorSub?.cancel();
    _monitor = ConnectivityMonitor(
      internetProbe: checkInternetReachability,
      backendProbe: () => checkBackendReachability(force: true),
    );
    _monitorSub = _monitor!.changes.listen(_applyNetworkStatus);

    _connSub?.cancel();
    _connSub = _connectivity.onConnectivityChanged.listen((results) async {
      final networkAvailable = results.any((r) => r != ConnectivityResult.none);
      if (!networkAvailable) {
        debugPrint(
            '[ConnectionService] Network interface lost — setting offline');
        _monitor?.markOffline();
        _setOnline(false);
      } else {
        // Network interface appeared. Use force:true to clear the scan cooldown
        // so subnet discovery can find the backend PC at its Wi-Fi IP.
        debugPrint(
            '[ConnectionService] Network interface restored — probing backend (force=true)');
        await checkBackendReachability(force: true);
      }
    });

    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      refreshConnectivity();
    });
  }

  /// Confirms real internet access, then GM-backend reachability.
  ///
  /// [force] bypasses the monitor's throttle (used right after a network
  /// change); normal polling is throttled to avoid excessive requests.
  @override
  Future<NetworkStatus> refreshConnectivity({bool force = false}) async {
    var monitor = _monitor;
    if (monitor == null) {
      // The indicator can mount before SystemProvider.initialize() finishes (or
      // when that failed). Start monitoring lazily so the dot never sticks on
      // "unknown" while the device is actually online.
      await initialize();
      monitor = _monitor;
      if (monitor == null) return _networkStatus;
    }
    return monitor.check(force: force);
  }

  /// Proves internet access with a real HTTP request to a public 204 endpoint.
  /// Returns false on airplane mode, connected-without-internet networks,
  /// captive portals and probe errors.
  Future<bool> checkInternetReachability() async {
    // A recent successful API call already proves this device is on the
    // network. Some desktops (VPNs, corporate proxies, desktop firewalls)
    // block these public probe endpoints while sync keeps working, which made
    // the header dot report offline on a connected PC.
    final lastSuccess = _lastApiSuccess;
    if (lastSuccess != null &&
        DateTime.now().difference(lastSuccess) <
            const Duration(minutes: 2)) {
      return true;
    }
    // Probe even when the platform reports no interface: connectivity_plus
    // can report ConnectivityResult.none on desktop/VPN setups.
    for (final url in _internetProbeUrls) {
      try {
        final uri = Uri.parse(url);
        final req = await _http.getUrl(uri).timeout(const Duration(seconds: 4));
        final resp = await req.close().timeout(const Duration(seconds: 4));
        await resp.drain<void>();
        if (resp.statusCode >= 200 && resp.statusCode < 400) return true;
      } catch (_) {
        // Try the next endpoint, then report no internet.
      }
    }
    return false;
  }

  void _applyNetworkStatus(NetworkStatus status) {
    if (_disposed || _networkStatus == status) return;
    _networkStatus = status;
    if (!_networkStatusController.isClosed) {
      _networkStatusController.add(status);
    }
  }

  DateTime? _lastCheckTime;
  DateTime? _lastApiSuccess;

  /// Update online status directly from authoritative API responses.
  void reportSuccess() {
    _lastCheckTime = DateTime.now();
    _lastApiSuccess = DateTime.now();
    // A live API response proves the connection; upgrade a stale offline dot
    // immediately instead of waiting for the next probe cycle.
    _monitor?.reportBackendSuccess();
    _setOnline(true);
  }

  void reportFailure(dynamic error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error.toString().contains('SocketException')) {
      _setOnline(false);
    }
  }

  /// Direct HTTP probe to /health endpoint.
  /// On failure, only re-resolves when the current URL is a non-loopback LAN
  /// address (hotspot IP may have changed). Never re-triggers discovery when
  /// already on 127.0.0.1 — avoids scan-storm / log-flood during offline mode.
  Future<bool> checkBackendReachability({bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _isOnline &&
        _lastCheckTime != null &&
        now.difference(_lastCheckTime!).inSeconds < 10) {
      return true;
    }
    _lastCheckTime = now;

    // Stage 1: quick probe of current URL
    try {
      final uri = Uri.parse(_baseUrl.trimRight()).resolve('/health');
      final req = await _http.getUrl(uri).timeout(const Duration(seconds: 3));
      final resp = await req.close().timeout(const Duration(seconds: 3));
      resp.drain();
      if (resp.statusCode == 200) {
        _setOnline(true);
        return true;
      }
    } catch (_) {}

    // Stage 2: Attempt re-discovery when current _baseUrl is unreachable.
    // When force=true (e.g. user initiated login or network change), always clear
    // the scan cooldown so subnet discovery can find the backend PC on Wi-Fi.
    // Also clear cooldown when _baseUrl is the loopback fallback (127.0.0.1) —
    // that means a previous scan returned nothing and we should retry sooner.
    if (_overrideBaseUrl == null) {
      final isLoopbackFallback = _baseUrl.contains('127.0.0.1');
      if (force || isLoopbackFallback) {
        AppConfig.clearCacheAndCooldown();
      } else {
        AppConfig.clearCache();
      }
      try {
        final freshUrl = await AppConfig.apiBaseUrl;
        if (freshUrl.isNotEmpty) {
          final uri2 = Uri.parse(freshUrl.trimRight()).resolve('/health');
          final req2 =
              await _http.getUrl(uri2).timeout(const Duration(seconds: 3));
          final resp2 = await req2.close().timeout(const Duration(seconds: 3));
          resp2.drain();
          if (resp2.statusCode == 200) {
            _baseUrl = freshUrl;
            _setOnline(true);
            return true;
          }
        }
      } catch (_) {}
    }

    _setOnline(false);
    return false;
  }

  /// Returns true when the device has an active network interface.
  /// This alone is NOT proof of internet access — see [hasInternet].
  /// Intentionally does NOT fall back to checkBackendReachability to avoid recursion.
  Future<bool> hasNetworkInterface() async {
    try {
      final results = await _connectivity.checkConnectivity();
      return results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return true; // assume network available if plugin fails
    }
  }

  /// True only when a real internet request succeeded. An active Wi-Fi or
  /// mobile interface is not sufficient proof (connected-without-internet).
  Future<bool> hasInternet() async {
    final monitor = _monitor;
    if (monitor == null) return checkInternetReachability();
    final status = await monitor.check();
    return status == NetworkStatus.online ||
        status == NetworkStatus.backendUnavailable;
  }

  void _setOnline(bool online) {
    if (_disposed) return;
    if (online && _isOnline) {
      // Already online. Do not restart the debounce on every 8s sync probe:
      // a constantly-cancelled debounce would never emit the recovery event.
      _onlineDebounce?.cancel();
      _onlineDebounce = null;
      return;
    }
    if (!online) {
      // Going offline: cancel any pending "go online" debounce and immediately set offline
      _onlineDebounce?.cancel();
      _onlineDebounce = null;
      if (_isOnline != false) {
        _isOnline = false;
        debugPrint(
            '[ConnectionService] Connection state changed: isOnline = false');
        if (!_statusController.isClosed) {
          _statusController.add(false);
        }
      }
    } else {
      // Going online: debounce to avoid false positives from brief LAN discovery hits.
      // Only emit true after the state stays online for 1.5 seconds.
      _onlineDebounce?.cancel();
      _onlineDebounce = Timer(const Duration(milliseconds: 1500), () {
        if (_isOnline != true) {
          _isOnline = true;
          debugPrint(
              '[ConnectionService] Connection state changed: isOnline = true');
          if (!_statusController.isClosed) {
            _statusController.add(true);
          }
        }
      });
    }
  }

  void dispose() {
    _disposed = true;
    _connSub?.cancel();
    _pingTimer?.cancel();
    _onlineDebounce?.cancel();
    _monitorSub?.cancel();
    _monitor?.dispose();
    _connSub = null;
    _pingTimer = null;
    _onlineDebounce = null;
    _monitorSub = null;
    _monitor = null;
    if (!_statusController.isClosed) {
      _statusController.close();
    }
    if (!_networkStatusController.isClosed) {
      _networkStatusController.close();
    }
  }
}
