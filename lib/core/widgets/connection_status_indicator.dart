import 'dart:async';

import 'package:flutter/material.dart';

import '../constants/colors.dart';
import '../services/sync/connectivity_monitor.dart';
import '../services/sync/connection_service.dart';

/// Blinking dot in the app header.
///
/// - green blink  → internet confirmed **and** GM server reachable
/// - amber blink  → internet works, GM server unreachable
/// - red blink    → no internet access
///
/// Reachability is re-checked on [refreshInterval] (the service also throttles
/// its own probes), so the dot recovers on its own when the internet returns.
class ConnectionStatusIndicator extends StatefulWidget {
  const ConnectionStatusIndicator({
    super.key,
    this.source,
    this.refreshInterval = const Duration(seconds: 30),
  });

  /// Defaults to the app's [ConnectionService] singleton.
  final ConnectionStatusSource? source;
  final Duration refreshInterval;

  @override
  State<ConnectionStatusIndicator> createState() =>
      _ConnectionStatusIndicatorState();
}

class _ConnectionStatusIndicatorState extends State<ConnectionStatusIndicator>
    with SingleTickerProviderStateMixin {
  late final ConnectionStatusSource _source;
  late final AnimationController _blink;
  late final Animation<double> _opacity;
  StreamSubscription<NetworkStatus>? _sub;
  Timer? _timer;
  NetworkStatus _status = NetworkStatus.unknown;

  @override
  void initState() {
    super.initState();
    _source = widget.source ?? ConnectionService();
    _status = _source.networkStatus;

    _blink = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _opacity = Tween<double>(begin: 0.25, end: 1.0).animate(_blink);

    _sub = _source.networkStatusChanges.listen(_onStatus);
    _timer = Timer.periodic(widget.refreshInterval, (_) => _refresh());
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    try {
      await _source.refreshConnectivity();
    } catch (_) {
      // Monitoring must never crash the UI; keep the last known state.
    }
  }

  void _onStatus(NetworkStatus status) {
    if (!mounted || status == _status) return;
    setState(() => _status = status);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    _blink.dispose();
    super.dispose();
  }

  /// Standalone installs have no GM server to reach, so an unreachable server
  /// must not be shown as offline while the internet is plainly working.
  NetworkStatus get _effectiveStatus =>
      (_status == NetworkStatus.backendUnavailable && !_source.backendRequired)
          ? NetworkStatus.online
          : _status;

  Color get _color => switch (_effectiveStatus) {
        NetworkStatus.online => AppColors.success,
        NetworkStatus.backendUnavailable => AppColors.warning,
        NetworkStatus.unknown => AppColors.warning,
        NetworkStatus.offline => AppColors.danger,
      };

  String get _message => switch (_effectiveStatus) {
        NetworkStatus.online => _source.backendRequired
            ? 'Online — internet and GM server reachable'
            : 'Online — internet available',
        NetworkStatus.backendUnavailable =>
          'Internet available — GM server unreachable',
        NetworkStatus.offline => 'Offline — no internet access',
        NetworkStatus.unknown => 'Checking connection…',
      };

  /// Hovering shows the tooltip on desktop; a tap (the only gesture on
  /// phones) reports the same status in a snack bar.
  void _reportStatus() {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        key: const ValueKey('connection-status-snackbar'),
        content: Row(
          children: [
            Icon(
              _effectiveStatus == NetworkStatus.online
                  ? Icons.wifi_rounded
                  : _effectiveStatus == NetworkStatus.offline
                      ? Icons.wifi_off_rounded
                      : Icons.wifi_find_rounded,
              color: Colors.white,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _message,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        backgroundColor: _color,
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = _color;
    final dot = Container(
      key: const ValueKey('connection-status-dot'),
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.5),
            blurRadius: 4,
            spreadRadius: 1,
          ),
        ],
      ),
    );
    return Tooltip(
      message: _message,
      child: Semantics(
        label: _message,
        button: true,
        child: InkResponse(
          onTap: _reportStatus,
          radius: 20,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: FadeTransition(opacity: _opacity, child: dot),
          ),
        ),
      ),
    );
  }
}
