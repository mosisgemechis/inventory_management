import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/core/utils/user_messages.dart';

void main() {
  group('HTTP translation', () {
    test('401 asks the user to sign in again', () {
      final message = httpMessage(401, '{"detail": "Invalid token"}');
      expect(message.title, 'Session expired');
      expect(message.message.toLowerCase(), contains('sign in again'));
      expect(message.message, isNot(contains('Invalid token')));
    });

    test('403 explains missing permission', () {
      expect(httpMessage(403, '').message, contains("don't have permission"));
    });

    test('404 and 409 provide refresh guidance', () {
      expect(httpMessage(404, '').message, contains("couldn't find"));
      expect(httpMessage(409, '').action, contains('Refresh'));
    });

    test('422 surfaces a safe server detail', () {
      final message = httpMessage(
        422,
        '{"detail": "Email domain cannot receive emails"}',
      );
      expect(message.message, 'Email domain cannot receive emails');
    });

    test('500 never exposes a raw body or stack trace', () {
      final message = httpMessage(
        500,
        '{"detail": "Traceback ... SqlAlchemyError at C:\\\\app\\\\db.py"}',
      );
      expect(message.title, 'Server problem');
      expect(message.message, isNot(contains('Traceback')));
      expect(message.message, isNot(contains('SqlAlchemy')));
      expect(message.oneLine, isNot(contains('C:\\')));
    });
  });

  group('describeError', () {
    test('HTTP exception becomes a friendly message without the raw body', () {
      final message = describeError(
        HttpException('HTTP 500: {"detail":"OperationalError: no such table"}'),
      );
      expect(message.message, isNot(contains('OperationalError')));
      expect(message.message, isNot(contains('no such table')));
    });

    test('socket failure explains connectivity', () {
      final message = describeError(const SocketException('Failed host lookup'));
      expect(message.message, contains('Unable to reach'));
      expect(message.action, contains('internet'));
    });

    test('timeout suggests checking the connection', () {
      final message = describeError(TimeoutException('slow'));
      expect(message.title, 'Connection timed out');
    });

    test('plain helpful service messages survive', () {
      final message = describeError(
        Exception('An account with this email address already exists.'),
      );
      expect(message.message, contains('already exists'));
    });

    test('unknown errors use a safe fallback', () {
      final message = describeError(StateError('bad state: 0xDEAD'));
      expect(message.title, 'Something went wrong');
      expect(message.oneLine, isNot(contains('0xDEAD')));
    });

    test('UserFacingException keeps its own message', () {
      final message = describeError(UserFacingException(const UserMessage(
        title: 'Logo not accepted',
        message: 'Use a PNG image.',
      )));
      expect(message.title, 'Logo not accepted');
      expect(message.message, 'Use a PNG image.');
    });
  });

  group('conflict copy', () {
    test('stock conflicts explain the competing change', () {
      final text = humanizeConflictReason(
          'concurrent modification of entity version 7');
      expect(text.toLowerCase(), contains('another device'));
      expect(text.length, lessThan(120));
    });

    test('insufficient stock is explicit', () {
      expect(
        humanizeConflictReason(
                'insufficient inventory was available during server-side validation')
            .toLowerCase(),
        contains("enough stock"),
      );
    });

    test('different conflicts do not share one generic message', () {
      final stock = humanizeConflictReason('insufficient stock');
      final duplicate = humanizeConflictReason('duplicate identifier');
      expect(stock, isNot(duplicate));
    });

    test('raw technical text is not echoed back', () {
      const raw =
          'IntegrityError(psycopg2.errors.UniqueViolation) duplicate key value violates unique constraint';
      final text = humanizeConflictReason(raw);
      expect(text, isNot(contains('psycopg2')));
      expect(text, isNot(contains('IntegrityError')));
    });

    test('technical detector distinguishes stack traces from sentences', () {
      expect(looksTechnical('Traceback (most recent call last)'), isTrue);
      expect(looksTechnical('Sale not completed. There isn\'t enough stock.'),
          isFalse);
    });
  });
}
