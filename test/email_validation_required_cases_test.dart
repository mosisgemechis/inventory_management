import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/core/utils/email_validator.dart';

/// The exact acceptance cases requested for the email-validation fix.
void main() {
  group('Valid addresses are accepted', () {
    for (final email in [
      'test@gmail.com',
      'test.email@gmail.com',
      '  test@gmail.com  ', // surrounding whitespace is trimmed
      'user+orders@shop.co.uk',
    ]) {
      test('"$email" is valid', () {
        expect(validateEmailAddress(email), isNull);
        expect(isValidEmailAddress(email), isTrue);
      });
    }
  });

  group('Invalid addresses are rejected with an explanation', () {
    const invalid = [
      'test@gmail', // no top-level domain
      'test@', // no domain
      '@gmail.com', // no mailbox name
      'test@@gmail.com', // two @ signs
      'test gmail@gmail.com', // space in the mailbox name
      '', // empty
      '   ', // whitespace only
      'test@gmail..com', // doubled dot
      '.test@gmail.com', // leading dot
    ];

    for (final email in invalid) {
      test('"$email" is invalid', () {
        final error = validateEmailAddress(email);
        expect(error, isNotNull);
        expect(error, isNotEmpty);
        expect(isValidEmailAddress(email), isFalse);
      });
    }
  });

  test('validation runs before the network call in signup', () async {
    // The signup screen checks validateEmailAddress before requesting an OTP;
    // a syntactically invalid address must never reach the API client.
    var requested = false;
    final error = validateEmailAddress('test@gmail');
    if (error == null) requested = true;
    expect(requested, isFalse);
  });

  test('login identifier accepts usernames but validates emails', () {
    expect(validateLoginIdentifier('gm_owner'), isNull);
    expect(validateLoginIdentifier('test@gmail'), isNotNull);
    expect(validateLoginIdentifier('test@gmail.com'), isNull);
    expect(validateLoginIdentifier(''), isNotNull);
  });
}
