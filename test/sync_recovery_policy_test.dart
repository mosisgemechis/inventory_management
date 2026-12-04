import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/core/services/outbox_service.dart';
import 'package:inventory_manager/core/services/subscription_sync_policy.dart';

void main() {
  group('Subscription reconciliation policy', () {
    test('an existing backend record always wins over the local cache', () {
      final decision = decideSubscriptionSync(
        remotePresent: true,
        localPresent: true,
        serverSeeded: true,
      );
      expect(decision.adoptRemote, isTrue);
      expect(decision.pushLocal, isFalse);
    });

    test('a backend record wins even when the local cache is empty', () {
      final decision = decideSubscriptionSync(
        remotePresent: true,
        localPresent: false,
        serverSeeded: false,
      );
      expect(decision.adoptRemote, isTrue);
      expect(decision.pushLocal, isFalse);
    });

    test('first pull seeds a missing server record from the local cache', () {
      final decision = decideSubscriptionSync(
        remotePresent: false,
        localPresent: true,
        serverSeeded: false,
      );
      expect(decision.adoptRemote, isFalse);
      expect(decision.pushLocal, isTrue);
    });

    test('a modified local cache is never re-pushed once the server is seeded',
        () {
      final decision = decideSubscriptionSync(
        remotePresent: false,
        localPresent: true,
        serverSeeded: true,
      );
      expect(decision.adoptRemote, isFalse);
      expect(decision.pushLocal, isFalse);
    });

    test('nothing to do when neither side has a plan', () {
      final decision = decideSubscriptionSync(
        remotePresent: false,
        localPresent: false,
        serverSeeded: false,
      );
      expect(decision.adoptRemote, isFalse);
      expect(decision.pushLocal, isFalse);
    });
  });

  group('Outbox retry backoff', () {
    test('grows exponentially and is capped at five minutes', () {
      expect(computeRetryDelaySeconds(0), 1);
      expect(computeRetryDelaySeconds(1), 2);
      expect(computeRetryDelaySeconds(3), 8);
      expect(computeRetryDelaySeconds(6), 64);
      expect(computeRetryDelaySeconds(9), 300);
      expect(computeRetryDelaySeconds(30), 300);
    });

    test('jitter only adds a bounded amount', () {
      final base = computeRetryDelaySeconds(3);
      final jittered = computeRetryDelaySeconds(3, jitterFraction: 1.0);
      expect(jittered, greaterThanOrEqualTo(base));
      expect(jittered, lessThanOrEqualTo(base + (base * 0.2).ceil()));
    });
  });
}
