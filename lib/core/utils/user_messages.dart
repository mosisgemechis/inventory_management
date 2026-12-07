import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// A short, human-readable message that is safe to show to a business user.
///
/// [technical] holds the original error for developer logs only. It must never
/// be rendered in the UI.
class UserMessage {
  const UserMessage({
    required this.title,
    required this.message,
    this.action,
    this.technical,
  });

  final String title;
  final String message;

  /// Optional next step, e.g. "Check your internet and try again."
  final String? action;
  final String? technical;

  /// One-line form for snackbars.
  String get oneLine => action == null || action!.isEmpty
      ? message
      : '$message $action';

  @override
  String toString() => '$title — $oneLine';
}

/// Raised by services when an operation failed for a reason that already has a
/// user-facing explanation. [technical] is kept for logs.
class UserFacingException implements Exception {
  UserFacingException(this.userMessage, {this.technical});

  final UserMessage userMessage;
  final Object? technical;

  factory UserFacingException.http(
    int statusCode,
    String rawBody, {
    String? fallbackAction,
    String? technical,
  }) =>
      UserFacingException(
        httpMessage(
          statusCode,
          rawBody,
          fallbackAction: fallbackAction,
        ),
        technical: technical ?? 'HTTP $statusCode: $rawBody',
      );

  String get title => userMessage.title;
  String get message => userMessage.message;

  @override
  String toString() => userMessage.oneLine;
}

const _networkAction = 'Check your internet connection and try again.';

/// Turns an arbitrary error into a short message a shop owner can understand.
///
/// Handles [UserFacingException], [HttpException] (including the
/// `HTTP <code>: <body>` shape used across the sync clients), socket/timeout
/// failures and everything else. Raw response bodies, SQL text, stack traces
/// and file paths are never returned — they are logged with [debugPrint].
UserMessage describeError(Object? error, {String? action}) {
  if (error is UserFacingException) {
    final base = error.userMessage;
    if (action == null) return base;
    return UserMessage(
      title: base.title,
      message: base.message,
      action: action,
      technical: base.technical,
    );
  }

  final text = error?.toString() ?? '';
  debugPrint('[USER ERROR] ${error.runtimeType}: $text');

  if (error is SocketException || text.contains('SocketException')) {
    return UserMessage(
      title: 'No connection',
      message: 'Unable to reach GM Inventory.',
      action: action ?? _networkAction,
      technical: text,
    );
  }
  if (error is TimeoutException || text.contains('TimeoutException')) {
    return UserMessage(
      title: 'Connection timed out',
      message: 'The server took too long to respond.',
      action: action ?? _networkAction,
      technical: text,
    );
  }
  if (error is HandshakeException || text.contains('HandshakeException')) {
    return UserMessage(
      title: 'Secure connection failed',
      message: 'We could not establish a secure connection to GM Inventory.',
      action: action ?? _networkAction,
      technical: text,
    );
  }

  if (error is HttpException) {
    final parsed = _parseHttpText(text);
    if (parsed != null) {
      return httpMessage(
        parsed.status,
        parsed.body,
        fallbackAction: action,
        technical: text,
      );
    }
    return UserMessage(
      title: 'Request failed',
      message: 'The request could not be completed.',
      action: action ?? 'Try again in a moment.',
      technical: text,
    );
  }

  if (error is StateError ||
      error is RangeError ||
      error is ArgumentError ||
      error is TypeError) {
    return UserMessage(
      title: 'Something went wrong',
      message: 'The operation could not be completed. Your saved data is safe.',
      action:
          action ?? 'Please try again. If it keeps happening, contact support.',
      technical: text,
    );
  }

  if (error is FormatException) {
    return UserMessage(
      title: 'Unexpected response',
      message: 'GM Inventory returned information we could not read.',
      action: action ?? 'Refresh and try again.',
      technical: text,
    );
  }

  // A service may throw `Exception('plain helpful sentence')`. Keep short,
  // non-technical sentences; replace anything that looks like a raw error.
  final cleaned = _cleanDetail(text);
  if (cleaned != null) {
    return UserMessage(
      title: 'Something needs attention',
      message: cleaned,
      action: action,
      technical: text,
    );
  }

  return UserMessage(
    title: 'Something went wrong',
    message: 'The operation could not be completed. Your saved data is safe.',
    action: action ?? 'Please try again. If it keeps happening, contact support.',
    technical: text,
  );
}

/// Maps an HTTP status plus response body to a user-facing message.
UserMessage httpMessage(
  int statusCode,
  String rawBody, {
  String? fallbackAction,
  String? technical,
}) {
  final detail = _extractServerDetail(rawBody);
  switch (statusCode) {
    case 400:
      return UserMessage(
        title: 'Check the details',
        message: detail ?? 'Some information was not accepted.',
        action: fallbackAction ?? 'Review the highlighted fields and try again.',
        technical: technical,
      );
    case 401:
      return UserMessage(
        title: detail != null ? 'Sign-in failed' : 'Session expired',
        message: detail ?? 'Your session has expired. Please sign in again.',
        action: fallbackAction,
        technical: technical,
      );
    case 403:
      return UserMessage(
        title: 'Not allowed',
        message: "You don't have permission to perform this action.",
        action: fallbackAction ?? 'Ask an administrator for access.',
        technical: technical,
      );
    case 404:
      return UserMessage(
        title: 'Not found',
        message: "We couldn't find the requested information.",
        action: fallbackAction ?? 'Refresh and try again.',
        technical: technical,
      );
    case 409:
      return UserMessage(
        title: 'Information changed',
        message: 'This information changed elsewhere.',
        action: fallbackAction ?? 'Refresh and review the latest version.',
        technical: technical,
      );
    case 413:
      return UserMessage(
        title: 'File too large',
        message: 'That file is larger than GM Inventory can accept.',
        action: fallbackAction ?? 'Choose a smaller file and try again.',
        technical: technical,
      );
    case 415:
      return UserMessage(
        title: 'Unsupported file',
        message: 'That file type is not supported.',
        action: fallbackAction ?? 'Choose a supported file and try again.',
        technical: technical,
      );
    case 422:
      return UserMessage(
        title: 'Check the details',
        message: detail ??
            'Some information is missing or incorrect. Check the highlighted fields.',
        action: fallbackAction ?? 'Correct the highlighted fields and try again.',
        technical: technical,
      );
    case 429:
      return UserMessage(
        title: 'Too many attempts',
        message: 'Please wait a moment before trying again.',
        action: fallbackAction,
        technical: technical,
      );
    default:
      if (statusCode >= 500) {
        return UserMessage(
          title: 'Server problem',
          message: 'Something went wrong on our side.',
          action: fallbackAction ?? 'Please try again later.',
          technical: technical,
        );
      }
      return UserMessage(
        title: 'Request failed',
        message: detail ?? 'The request could not be completed.',
        action: fallbackAction ?? 'Try again.',
        technical: technical,
      );
  }
}

class _HttpText {
  const _HttpText(this.status, this.body);
  final int status;
  final String body;
}

_HttpText? _parseHttpText(String text) {
  final match = RegExp(r'HTTP\s+(\d{3})\s*:?\s*([\s\S]*)').firstMatch(text);
  if (match == null) return null;
  return _HttpText(int.parse(match.group(1)!), match.group(2) ?? '');
}

/// Extracts a human `detail`/`message` from a FastAPI error body, rejecting
/// anything that looks like a server trace or SQL error.
String? _extractServerDetail(String rawBody) {
  if (rawBody.trim().isEmpty) return null;
  String? candidate;
  try {
    final decoded = jsonDecode(rawBody);
    if (decoded is Map) {
      final detail = decoded['detail'] ?? decoded['message'] ?? decoded['error'];
      if (detail is String) {
        candidate = detail;
      } else if (detail is List && detail.isNotEmpty) {
        final first = detail.first;
        if (first is Map && first['msg'] is String) {
          candidate = first['msg'] as String;
        }
      }
    } else if (decoded is String) {
      candidate = decoded;
    }
  } catch (_) {
    candidate = rawBody;
  }
  return _cleanDetail(candidate);
}

/// Returns a short sentence, or null when [value] looks technical.
String? _cleanDetail(String? value) {
  if (value == null) return null;
  var text = value.trim();
  if (text.isEmpty) return null;
  text = text.replaceFirst(RegExp(r'^(Exception|Error):\s*'), '');
  if (text.length > 220) return null;
  final lower = text.toLowerCase();
  const blocked = [
    'traceback',
    'sqlalchemy',
    'integrityerror',
    'operationalerror',
    'stack trace',
    'dart:',
    'package:',
    '.dart:',
    'socketexception',
    'typeerror',
    'null check operator',
    'stringify',
    'c:\\',
    '/home/',
    '/users/',
    '<html',
    'http 4',
    'http 5',
    'exception:',
  ];
  for (final marker in blocked) {
    if (lower.contains(marker)) return null;
  }
  // Reject JSON blobs and very uppercase/technical tokens.
  if (text.startsWith('{') || text.startsWith('[')) return null;
  if (RegExp(r'^[A-Z_]{4,}(Error|Exception)$').hasMatch(text)) return null;
  return text;
}

/// Short user-facing explanation for a server rejection reason.
///
/// The full original reason stays in logs and `conflictData`; this only decides
/// what the business user reads.
String humanizeConflictReason(String? rawReason) {
  final raw = (rawReason ?? '').trim();
  if (raw.isEmpty) {
    return 'The server rejected this change. Review the record and try again.';
  }
  final r = raw.toLowerCase();

  bool has(List<String> needles) => needles.any(r.contains);

  if (has(['insufficient', 'not enough stock', 'out of stock', 'oversell', 'negative stock', 'stock available'])) {
    return "There isn't enough stock available for this item.";
  }
  if (has(['duplicate', 'already exists', 'unique constraint', 'duplicate identifier'])) {
    return 'This looks like a duplicate of a record that already exists.';
  }
  if (has(['batch', 'expiry', 'expired'])) {
    return 'This batch could not be updated. Refresh and try again.';
  }
  if (has(['concurrent', 'version', 'conflict', 'modified', 'stale'])) {
    return 'Another device changed this record first. Review the latest version.';
  }
  if (has(['not found', 'does not exist', 'missing', 'invalid reference', 'foreign key'])) {
    return 'The related record no longer exists. Refresh and try again.';
  }
  if (has(['permission', 'forbidden', 'unauthori', 'not allowed', 'access denied'])) {
    return "You don't have permission to make this change.";
  }
  if (has(['validation', 'invalid', 'required field', 'malformed', 'schema'])) {
    return 'Some information was not accepted. Check the record and try again.';
  }
  if (has(['timeout', 'timed out', 'unreachable', 'connection'])) {
    return 'The server could not be reached. Your change is still saved on this device.';
  }
  return 'The server rejected this change. Review the record and try again.';
}

/// Whether [value] looks like a developer-facing error rather than a sentence.
bool looksTechnical(String? value) => _cleanDetail(value) == null;
