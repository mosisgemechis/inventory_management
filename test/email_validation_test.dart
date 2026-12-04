import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:inventory_manager/core/l10n/l10n.dart';
import 'package:inventory_manager/core/services/auth_service.dart';
import 'package:inventory_manager/core/services/theme_service.dart';
import 'package:inventory_manager/core/utils/email_validator.dart';
import 'package:inventory_manager/features/auth/auth_ui.dart';
import 'package:inventory_manager/features/auth/login_screen.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('validateEmailAddress', () {
    test('accepts conventional addresses', () {
      expect(validateEmailAddress('user@example.com'), isNull);
      expect(validateEmailAddress('first.last@example.com'), isNull);
      expect(validateEmailAddress('user+tag@example.com'), isNull);
      expect(validateEmailAddress("o'brien@example.ie"), isNull);
      expect(validateEmailAddress('user_name-1@example-shop.com'), isNull);
    });

    test('accepts subdomains and long extensions', () {
      expect(validateEmailAddress('user@mail.example.com'), isNull);
      expect(validateEmailAddress('user@a.b.c.example.co.uk'), isNull);
      // Regression: the old regex capped extensions at 4 characters.
      expect(validateEmailAddress('user@example.technology'), isNull);
      expect(validateEmailAddress('user@example.travel'), isNull);
      expect(validateEmailAddress('user@example.xn--p1ai'), isNull);
    });

    test('rejects a missing domain extension', () {
      expect(validateEmailAddress('user@example'), contains('extension'));
      expect(validateEmailAddress('user@localhost'), contains('extension'));
    });

    test('rejects a missing @', () {
      expect(validateEmailAddress('userexample.com'), contains('"@"'));
      expect(validateEmailAddress('userexamplecom'), contains('"@"'));
    });

    test('rejects multiple @ symbols', () {
      expect(validateEmailAddress('user@@example.com'), contains('single "@"'));
      expect(validateEmailAddress('a@b@c.com'), contains('single "@"'));
    });

    test('rejects spaces', () {
      expect(validateEmailAddress('user name@example.com'), contains('spaces'));
      expect(validateEmailAddress('user@exa mple.com'), contains('spaces'));
    });

    test('rejects empty addresses', () {
      expect(validateEmailAddress(''), contains('enter your email'));
      expect(validateEmailAddress('   '), contains('enter your email'));
      expect(validateEmailAddress(null), contains('enter your email'));
    });

    test('treats leading/trailing whitespace as trim, not a format error', () {
      expect(validateEmailAddress('  user@example.com  '), isNull);
      expect(validateEmailAddress('\tuser@example.com\n'), isNull);
    });

    test('rejects misplaced dots and bad domain labels', () {
      expect(validateEmailAddress('.user@example.com'), contains('Dots'));
      expect(validateEmailAddress('user.@example.com'), contains('Dots'));
      expect(validateEmailAddress('us..er@example.com'), contains('Dots'));
      expect(validateEmailAddress('user@-example.com'), contains('domain'));
      expect(validateEmailAddress('user@example-.com'), contains('domain'));
      expect(validateEmailAddress('user@example..com'), contains('dot'));
      expect(validateEmailAddress('user@example.1a'), contains('extension'));
    });
  });

  group('validateLoginIdentifier', () {
    test('accepts usernames and valid emails', () {
      expect(validateLoginIdentifier('cashier_1'), isNull);
      expect(validateLoginIdentifier('user@example.com'), isNull);
      expect(validateLoginIdentifier('  user@example.com '), isNull);
    });

    test('rejects malformed emails and empty input', () {
      expect(validateLoginIdentifier(''), contains('enter your username'));
      expect(validateLoginIdentifier('bad@@mail.com'), contains('single "@"'));
      expect(validateLoginIdentifier('user@example'), contains('extension'));
      expect(validateLoginIdentifier('user name'), contains('spaces'));
      expect(validateLoginIdentifier('ab'), contains('at least 3'));
    });
  });

  group('Login form submission', () {
    testWidgets('invalid email shows a field error and never signs in',
        (tester) async {
      await tester.pumpWidget(_authHost(const LoginScreen()));
      await tester.pump(const Duration(milliseconds: 600));

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      await tester.enterText(fields.first, 'user@@example.com');
      await tester.enterText(fields.last, 'Password123!');
      await tester.pump();

      await tester.ensureVisible(find.byType(AuthPrimaryButton));
      await tester.tap(find.byType(AuthPrimaryButton));
      await tester.pump(const Duration(milliseconds: 300));

      // Field-level message, not just a banner, and no request was attempted.
      expect(find.textContaining('single "@"'), findsWidgets);
      final button = tester.widget<AuthPrimaryButton>(
        find.byType(AuthPrimaryButton),
      );
      expect(button.loading, isFalse);
      // Still on the login screen.
      expect(find.textContaining('Sign In'), findsWidgets);

      // Correcting the address clears the field error.
      await tester.enterText(fields.first, 'user@example.com');
      await tester.pump();
      expect(find.textContaining('single "@"'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('empty identifier is blocked before the auth service',
        (tester) async {
      await tester.pumpWidget(_authHost(const LoginScreen()));
      await tester.pump(const Duration(milliseconds: 600));

      await tester.enterText(find.byType(TextField).last, 'Password123!');
      await tester.pump();
      await tester.ensureVisible(find.byType(AuthPrimaryButton));
      await tester.tap(find.byType(AuthPrimaryButton));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('enter your username or email'), findsWidgets);
      expect(
        tester
            .widget<AuthPrimaryButton>(find.byType(AuthPrimaryButton))
            .loading,
        isFalse,
      );

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Registration form submission', () {
    testWidgets('invalid email keeps the user on step one with a field error',
        (tester) async {
      await tester.pumpWidget(_authHost(const SignupScreen()));
      await tester.pump(const Duration(milliseconds: 600));

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(3));
      await tester.enterText(fields.at(0), 'Test Owner');
      await tester.enterText(fields.at(1), 'testowner');
      await tester.enterText(fields.at(2), 'owner@example');
      await tester.pump();

      await tester.ensureVisible(find.byType(AuthPrimaryButton));
      await tester.tap(find.byType(AuthPrimaryButton));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('extension'), findsWidgets);
      // Step one is still showing, so registration was not submitted.
      expect(find.text('Create your account'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
