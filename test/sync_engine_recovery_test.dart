import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/sync_recovery_scenarios.dart';

/// Host (Windows) runner for the sync recovery scenarios.
///
/// The same scenarios also run on a real Android device through
/// `integration_test/sync_recovery_test.dart`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_test installs a mock HttpClient that answers every request with
  // 400. These scenarios need a real loopback backend.
  HttpOverrides.global = null;
  defineSyncRecoveryTests();
}
