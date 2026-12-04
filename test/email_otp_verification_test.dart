import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:inventory_manager/core/l10n/l10n.dart';
import 'package:inventory_manager/core/services/auth_service.dart';
import 'package:inventory_manager/core/services/theme_service.dart';
import 'package:inventory_manager/features/auth/auth_ui.dart';
import 'package:inventory_manager/features/auth/signup_screen.dart';

Widget _authHost(Widget screen) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<LocalizationService>(
        create: (_) => LocalizationService(),
      ),
      ChangeNotifierProvider<ThemeService>(create: (_) => ThemeService()),
      ChangeNotifierProvider<AuthService>.value(value: AuthService()),
    ],
    child: MaterialApp(home: screen),
  );
}

Future<void> _tapPrimary(WidgetTester tester) async {
  await tester.ensureVisible(find.byType(AuthPrimaryButton));
  await tester.tap(find.byType(AuthPrimaryButton));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

/// Fills steps 1–3 and moves to the verification step.
Future<void> _reachVerificationStep(
  WidgetTester tester, {
  required SignupOtpRequest requestOtp,
  required bool online,
  SignupOtpVerify? verifyOtp,
}) async {
  await tester.pumpWidget(
    _authHost(
      SignupScreen(
        requestOtp: requestOtp,
        verifyOtp: verifyOtp,
        connectivityCheck: () async => online,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));

  // Step 1 — account details.
  var fields = find.byType(TextField);
  await tester.enterText(fields.at(0), 'Test Owner');
  await tester.enterText(fields.at(1), 'testowner');
  await tester.enterText(fields.at(2), 'owner@example.com');
  await tester.pump();
  await _tapPrimary(tester);

  // Step 2 — password.
  fields = find.byType(TextField);
  await tester.enterText(fields.at(0), 'Password123!');
  await tester.enterText(fields.at(1), 'Password123!');
  await tester.pump();
  await _tapPrimary(tester);

  // Step 3 — business details and terms, then request the code.
  await tester.enterText(find.byType(TextField).at(0), 'Test Shop');
  await tester.tap(find.text('I agree to the '));
  await tester.pump();
  await _tapPrimary(tester);
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('verification step shows the target email and resend countdown',
      (tester) async {
    var requests = 0;
    await _reachVerificationStep(
      tester,
      requestOtp: (email) async {
        requests++;
        expect(email, 'owner@example.com');
        return {'sent': true, 'resend_after': 60};
      },
      online: true,
    );

    expect(requests, 1);
    final emailText = tester.widget<Text>(
      find.byKey(const ValueKey<String>('verification_email')),
    );
    expect(emailText.data, 'owner@example.com');
    expect(find.textContaining('Resend code in 60s'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);

    // The countdown ticks down and hides the resend action while active.
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Resend code in 59s'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('short code shows an inline field error and never verifies',
      (tester) async {
    var verifies = 0;
    await _reachVerificationStep(
      tester,
      requestOtp: (_) async => {'sent': true, 'resend_after': 60},
      verifyOtp: (_, __) async {
        verifies++;
        return {'verification_token': 'token'};
      },
      online: true,
    );

    await tester.enterText(find.byType(TextField).first, '123');
    await tester.pump();
    await _tapPrimary(tester);

    expect(verifies, 0);
    expect(find.text('Enter the 6-digit code from your email'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('offline verification shows an internet-required message',
      (tester) async {
    var requests = 0;
    await _reachVerificationStep(
      tester,
      requestOtp: (_) async {
        requests++;
        return {'sent': true, 'resend_after': 60};
      },
      online: false,
    );

    expect(requests, 0);
    expect(
      find.byKey(const ValueKey<String>('otp_offline')),
      findsOneWidget,
    );
    expect(find.textContaining('Internet connection is required'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('incorrect code from the backend is shown inline',
      (tester) async {
    await _reachVerificationStep(
      tester,
      requestOtp: (_) async => {'sent': true, 'resend_after': 60},
      verifyOtp: (email, code) async {
        expect(email, 'owner@example.com');
        expect(code, '123456');
        throw Exception('That code is incorrect. Please check the digits and try again.');
      },
      online: true,
    );

    await tester.enterText(find.byType(TextField).first, '123456');
    await tester.pump();
    await _tapPrimary(tester);

    expect(find.textContaining('code is incorrect'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
