import 'dart:io';

import 'package:integration_test/integration_test.dart';

import '../test/support/sync_recovery_scenarios.dart';

/// On-device (Android) runner for the same sync recovery scenarios that run on
/// Windows: backend outage, automatic resumption, and 401 token recovery.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  defineSyncRecoveryTests();
}
