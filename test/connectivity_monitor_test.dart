import 'package:flutter_test/flutter_test.dart';

import 'package:inventory_manager/core/db/app_database.dart';
import 'package:inventory_manager/core/services/database_service.dart';
import 'package:inventory_manager/core/services/sync/connectivity_monitor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ConnectivityMonitor', () {
    test('online requires both internet and GM backend', () async {
      var backendProbes = 0;
      final monitor = ConnectivityMonitor(
        internetProbe: () async => true,
        backendProbe: () async {
          backendProbes++;
          return true;
        },
      );

      expect(await monitor.check(), NetworkStatus.online);
      expect(monitor.internetAvailable, isTrue);
      expect(monitor.backendAvailable, isTrue);
      expect(backendProbes, 1);
      monitor.dispose();
    });

    test('Wi-Fi interface up without real internet is offline', () async {
      var backendProbes = 0;
      final monitor = ConnectivityMonitor(
        // The interface exists but no public host answers.
        internetProbe: () async => false,
        backendProbe: () async {
          backendProbes++;
          return true;
        },
      );

      expect(await monitor.check(), NetworkStatus.offline);
      expect(monitor.internetAvailable, isFalse);
      // No point probing the backend once internet is proven absent.
      expect(backendProbes, 0);
      monitor.dispose();
    });

    test('internet available but GM backend down is not reported online',
        () async {
      final monitor = ConnectivityMonitor(
        internetProbe: () async => true,
        backendProbe: () async => false,
      );

      expect(await monitor.check(), NetworkStatus.backendUnavailable);
      expect(monitor.internetAvailable, isTrue);
      expect(monitor.backendAvailable, isFalse);
      monitor.dispose();
    });

    test('recovers automatically when internet returns', () async {
      var internet = false;
      var backend = false;
      final monitor = ConnectivityMonitor(
        internetProbe: () async => internet,
        backendProbe: () async => backend,
      );
      final seen = <NetworkStatus>[];
      final sub = monitor.changes.listen(seen.add);

      expect(await monitor.check(), NetworkStatus.offline);

      backend = true;
      expect(await monitor.check(force: true), NetworkStatus.offline);

      internet = true;
      expect(await monitor.check(force: true), NetworkStatus.online);

      await Future<void>.delayed(Duration.zero);
      expect(seen, [NetworkStatus.offline, NetworkStatus.online]);

      await sub.cancel();
      monitor.dispose();
    });

    test('markOffline reflects airplane mode immediately', () async {
      var internet = true;
      final monitor = ConnectivityMonitor(
        internetProbe: () async => internet,
        backendProbe: () async => true,
      );
      expect(await monitor.check(), NetworkStatus.online);

      final seen = <NetworkStatus>[];
      final sub = monitor.changes.listen(seen.add);
      monitor.markOffline();
      await Future<void>.delayed(Duration.zero);

      expect(monitor.status, NetworkStatus.offline);
      expect(monitor.backendAvailable, isFalse);
      expect(seen, [NetworkStatus.offline]);

      internet = true;
      expect(await monitor.check(force: true), NetworkStatus.online);

      await sub.cancel();
      monitor.dispose();
    });

    test('probe errors are handled as unreachable', () async {
      final monitor = ConnectivityMonitor(
        internetProbe: () async => throw const SocketExceptionStub(),
        backendProbe: () async => throw StateError('boom'),
      );

      expect(await monitor.check(), NetworkStatus.offline);
      monitor.dispose();
    });

    test('checks are throttled unless forced', () async {
      var internetProbes = 0;
      final monitor = ConnectivityMonitor(
        internetProbe: () async {
          internetProbes++;
          return true;
        },
        backendProbe: () async => true,
        minimumInterval: const Duration(seconds: 30),
      );

      expect(await monitor.check(), NetworkStatus.online);
      expect(await monitor.check(), NetworkStatus.online);
      expect(internetProbes, 1);

      expect(await monitor.check(force: true), NetworkStatus.online);
      expect(internetProbes, 2);
      monitor.dispose();
    });

    test('concurrent checks share a single probe pass', () async {
      var internetProbes = 0;
      final monitor = ConnectivityMonitor(
        internetProbe: () async {
          internetProbes++;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return true;
        },
        backendProbe: () async => true,
      );

      await Future.wait([monitor.check(), monitor.check(), monitor.check()]);
      expect(internetProbes, 1);
      monitor.dispose();
    });

    test('offline status does not block offline-first local operations',
        () async {
      AppDatabase.forceInMemory = true;
      final db = DatabaseService();
      db.resetForTest();
      await db.ensureInitialized();

      final monitor = ConnectivityMonitor(
        internetProbe: () async => false,
        backendProbe: () async => true,
      );
      expect(await monitor.check(), NetworkStatus.offline);

      // Local (Drift/SQLite) writes and reads still work with no internet.
      await db.saveSetting('offline_probe_key', 'value-1');
      expect(await db.getSetting('offline_probe_key'), 'value-1');

      monitor.dispose();
    });
  });
}

/// Local stand-in so the test does not depend on dart:io exception types.
class SocketExceptionStub implements Exception {
  const SocketExceptionStub();
}
