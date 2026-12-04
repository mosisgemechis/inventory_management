import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:inventory_manager/core/constants/colors.dart';
import 'package:inventory_manager/core/services/sync/connectivity_monitor.dart';
import 'package:inventory_manager/core/widgets/connection_status_indicator.dart';

class _FakeConnectionSource implements ConnectionStatusSource {
  _FakeConnectionSource(this._status, {this.backendRequired = true});

  @override
  final bool backendRequired;

  NetworkStatus _status;
  final StreamController<NetworkStatus> _controller =
      StreamController<NetworkStatus>.broadcast();
  int refreshes = 0;

  @override
  NetworkStatus get networkStatus => _status;

  @override
  Stream<NetworkStatus> get networkStatusChanges => _controller.stream;

  @override
  Future<void> refreshConnectivity() async {
    refreshes++;
  }

  void emit(NetworkStatus status) {
    _status = status;
    _controller.add(status);
  }

  Future<void> dispose() => _controller.close();
}

Future<Color> _dotColor(WidgetTester tester) async {
  final container = tester.widget<Container>(
    find.byKey(const ValueKey('connection-status-dot')),
  );
  return (container.decoration! as BoxDecoration).color!;
}

Future<void> _pumpIndicator(
    WidgetTester tester, ConnectionStatusSource source) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: ConnectionStatusIndicator(
            source: source,
            refreshInterval: const Duration(hours: 1),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('no internet shows a blinking red dot', (tester) async {
    final source = _FakeConnectionSource(NetworkStatus.offline);
    await _pumpIndicator(tester, source);
    await tester.pump();

    expect(await _dotColor(tester), AppColors.danger);
    expect(find.byTooltip('Offline — no internet access'), findsOneWidget);
    // Red blinks too (the old indicator only animated while green).
    expect(find.byType(FadeTransition), findsWidgets);
    expect(source.refreshes, greaterThan(0));

    await tester.pumpWidget(const SizedBox.shrink());
    await source.dispose();
  });

  testWidgets('internet without the GM server shows amber, not green',
      (tester) async {
    final source = _FakeConnectionSource(NetworkStatus.online);
    await _pumpIndicator(tester, source);
    await tester.pump();

    source.emit(NetworkStatus.backendUnavailable);
    await tester.pump();

    expect(await _dotColor(tester), AppColors.warning);
    expect(
      find.byTooltip('Internet available — GM server unreachable'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await source.dispose();
  });

  testWidgets('standalone install stays green when no server is configured',
      (tester) async {
    // No GM backend configured: the internet probe succeeding is enough, and an
    // unreachable server must not be shown as offline.
    final source = _FakeConnectionSource(NetworkStatus.online,
        backendRequired: false);
    await _pumpIndicator(tester, source);
    await tester.pump();

    source.emit(NetworkStatus.backendUnavailable);
    await tester.pump();

    expect(await _dotColor(tester), AppColors.success);
    expect(find.byTooltip('Online — internet available'), findsOneWidget);

    source.emit(NetworkStatus.offline);
    await tester.pump();
    expect(await _dotColor(tester), AppColors.danger);

    await tester.pumpWidget(const SizedBox.shrink());
    await source.dispose();
  });

  testWidgets('green only when internet and backend are confirmed',
      (tester) async {
    final source = _FakeConnectionSource(NetworkStatus.offline);
    await _pumpIndicator(tester, source);
    await tester.pump();
    expect(await _dotColor(tester), AppColors.danger);

    source.emit(NetworkStatus.online);
    await tester.pump();

    expect(await _dotColor(tester), AppColors.success);
    expect(
      find.byTooltip('Online — internet and GM server reachable'),
      findsOneWidget,
    );

    // Losing the internet returns the indicator to red.
    source.emit(NetworkStatus.offline);
    await tester.pump();
    expect(await _dotColor(tester), AppColors.danger);

    await tester.pumpWidget(const SizedBox.shrink());
    await source.dispose();
  });
}
