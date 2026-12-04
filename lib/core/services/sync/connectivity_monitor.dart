import 'dart:async';

/// What the connection indicator and the sync layer know about the device.
///
/// Internet access and GM-backend reachability are tracked separately: a shop
/// PC on the same LAN can still be reachable while the internet is down, and a
/// working internet connection says nothing about whether the GM server is up.
enum NetworkStatus {
  /// No check has completed yet.
  unknown,

  /// The internet answered and the GM backend answered.
  online,

  /// The internet answered, but the GM backend did not.
  backendUnavailable,

  /// No internet access (airplane mode, dead Wi-Fi, connected without
  /// internet, captive portal).
  offline,
}

/// A probe that returns true when its target answered.
typedef ReachabilityProbe = Future<bool> Function();

/// The connection facts the UI needs. Implemented by the app's
/// `ConnectionService`; tests supply a fake instead of a real network.
abstract class ConnectionStatusSource {
  NetworkStatus get networkStatus;
  Stream<NetworkStatus> get networkStatusChanges;
  Future<void> refreshConnectivity();

  /// Whether this install actually talks to a GM backend.
  ///
  /// A standalone shop has no server to reach, so "backend unavailable" must
  /// never be presented as being offline. [ConnectionService] overrides this
  /// based on whether a server URL was explicitly configured.
  bool get backendRequired => true;
}

/// Combines two independent probes into one [NetworkStatus].
///
/// An active Wi-Fi/mobile interface is deliberately *not* treated as proof of
/// internet access — [internetProbe] must make a real reachability request.
/// Checks are de-duplicated and throttled by [minimumInterval] so polling the
/// indicator does not generate excessive network traffic. Probe failures are
/// swallowed and reported as "not reachable".
class ConnectivityMonitor {
  ConnectivityMonitor({
    required ReachabilityProbe internetProbe,
    required ReachabilityProbe backendProbe,
    this.minimumInterval = const Duration(seconds: 20),
  })  : _internetProbe = internetProbe,
        _backendProbe = backendProbe;

  final ReachabilityProbe _internetProbe;
  final ReachabilityProbe _backendProbe;
  final Duration minimumInterval;

  final StreamController<NetworkStatus> _controller =
      StreamController<NetworkStatus>.broadcast();

  NetworkStatus _status = NetworkStatus.unknown;
  bool _internetAvailable = false;
  bool _backendAvailable = false;
  DateTime? _lastCheck;
  Future<NetworkStatus>? _inFlight;
  bool _disposed = false;

  NetworkStatus get status => _status;
  bool get internetAvailable => _internetAvailable;
  bool get backendAvailable => _backendAvailable;
  Stream<NetworkStatus> get changes => _controller.stream;

  /// Re-checks connectivity. Returns the (possibly cached) current status.
  Future<NetworkStatus> check({bool force = false}) {
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;

    final last = _lastCheck;
    final throttled = !force &&
        _status != NetworkStatus.unknown &&
        last != null &&
        DateTime.now().difference(last) < minimumInterval;
    if (throttled) return Future<NetworkStatus>.value(_status);

    final future = _run();
    _inFlight = future;
    return future.whenComplete(() => _inFlight = null);
  }

  Future<NetworkStatus> _run() async {
    _lastCheck = DateTime.now();

    // Internet first: without it there is no point probing a remote backend.
    final internet = await _safeProbe(_internetProbe);
    if (!internet) {
      _apply(
        internet: false,
        backend: false,
        status: NetworkStatus.offline,
      );
      return _status;
    }

    final backend = await _safeProbe(_backendProbe);
    _apply(
      internet: true,
      backend: backend,
      status: backend ? NetworkStatus.online : NetworkStatus.backendUnavailable,
    );
    return _status;
  }

  Future<bool> _safeProbe(ReachabilityProbe probe) async {
    try {
      return await probe();
    } catch (_) {
      return false;
    }
  }

  /// The platform reported no network interface (airplane mode, Wi-Fi off).
  /// Skips probes entirely and reports [NetworkStatus.offline] immediately.
  void markOffline() {
    _lastCheck = DateTime.now();
    _apply(internet: false, backend: false, status: NetworkStatus.offline);
  }

  /// An authenticated API response proves the connection works right now.
  ///
  /// It upgrades a stale offline state immediately: some desktop networks
  /// block the public internet probes while the app's own server answers and
  /// sync runs, and the dot must not keep claiming "offline" in that case.
  void reportBackendSuccess() {
    _backendAvailable = true;
    if (_status != NetworkStatus.online) {
      _apply(internet: true, backend: true, status: NetworkStatus.online);
    }
  }

  void _apply({
    required bool internet,
    required bool backend,
    required NetworkStatus status,
  }) {
    _internetAvailable = internet;
    _backendAvailable = backend;
    if (_disposed || _status == status) return;
    _status = status;
    if (!_controller.isClosed) _controller.add(status);
  }

  void dispose() {
    _disposed = true;
    if (!_controller.isClosed) _controller.close();
  }
}
