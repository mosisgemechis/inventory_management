/// Shared email / login-identifier validation.
///
/// Structural validation (dot-atom local part + DNS-shaped domain) instead of
/// the previous one-line regex, which capped extensions at 4 characters (so
/// `name@example.technology` was rejected) and allowed dots anywhere in the
/// name (so `.name@example.com` and `a..b@example.com` were accepted).
///
/// Returns `null` when the value is valid, or a user-facing message saying what
/// is wrong. Callers trim before validating, so leading/trailing whitespace is
/// not treated as part of the address.

final RegExp _localPartPattern = RegExp(r"^[A-Za-z0-9!#$%&'*+/=?^_`{|}~.-]+$");
final RegExp _domainLabelPattern =
    RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$');
final RegExp _topLevelDomainPattern =
    RegExp(r'^(?:[A-Za-z]{2,63}|xn--[A-Za-z0-9-]{2,59})$');
final RegExp _whitespacePattern = RegExp(r'\s');

/// Validates [raw] as an email address and returns an error message, or null.
String? validateEmailAddress(String? raw) {
  final value = (raw ?? '').trim();
  if (value.isEmpty) return 'Please enter your email address.';
  if (value.length > 254) return 'Email address is too long.';
  if (_whitespacePattern.hasMatch(value)) {
    return 'Email addresses cannot contain spaces.';
  }

  final atParts = value.split('@');
  if (atParts.length == 1) {
    return 'Email must include "@" and a domain, e.g. name@example.com.';
  }
  if (atParts.length > 2) {
    return 'Email must contain a single "@" symbol.';
  }

  final local = atParts[0];
  final domain = atParts[1];

  if (local.isEmpty) return 'Email must include a name before "@".';
  if (local.length > 64) return 'The part before "@" is too long.';
  if (local.startsWith('.') || local.endsWith('.') || local.contains('..')) {
    return 'Dots in the email name cannot be first, last or doubled.';
  }
  if (!_localPartPattern.hasMatch(local)) {
    return 'Email contains characters that are not allowed.';
  }

  if (domain.isEmpty) {
    return 'Email must include a domain after "@", e.g. name@example.com.';
  }
  if (domain.startsWith('.') || domain.endsWith('.') || domain.contains('..')) {
    return 'Email domain has an invalid dot.';
  }

  final labels = domain.split('.');
  if (labels.length < 2) {
    return 'Email domain needs an extension, e.g. name@example.com.';
  }
  for (final label in labels) {
    if (!_domainLabelPattern.hasMatch(label)) {
      return 'Email domain is not valid.';
    }
  }
  if (!_topLevelDomainPattern.hasMatch(labels.last)) {
    return 'Email domain extension is not valid.';
  }
  return null;
}

bool isValidEmailAddress(String? raw) => validateEmailAddress(raw) == null;

/// The sign-in field accepts either a username or an email address.
///
/// Anything containing "@" is held to the full email rules; anything else is a
/// username and must match the 3+ character nickname rule. This keeps username
/// logins working while malformed addresses never reach the network.
String? validateLoginIdentifier(String? raw) {
  final value = (raw ?? '').trim();
  if (value.isEmpty) return 'Please enter your username or email.';
  if (value.contains('@')) return validateEmailAddress(value);
  if (_whitespacePattern.hasMatch(value)) {
    return 'Usernames cannot contain spaces.';
  }
  if (value.length < 3) return 'Username must be at least 3 characters long.';
  return null;
}
