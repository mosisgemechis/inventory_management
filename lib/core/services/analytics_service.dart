import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Product analytics and crash reporting, backed by PostHog.
///
/// Both are opt-outable from Settings. Reporting only starts when a project
/// token is supplied in `.env`; without one every method is a no-op so the app
/// works exactly as before. Business records (stock, sales, customers) are
/// never attached to an event or a crash report.
class AnalyticsService extends ChangeNotifier {
  AnalyticsService._();

  static final AnalyticsService instance = AnalyticsService._();

  static const String _analyticsKey = 'analytics_enabled';
  static const String _crashReportsKey = 'crash_reports_enabled';
  static const String _defaultHost = 'https://us.i.posthog.com';

  SharedPreferences? _prefs;
  bool _analyticsEnabled = true;
  bool _crashReportsEnabled = true;
  bool _configured = false;
  String? _host;

  bool get analyticsEnabled => _analyticsEnabled;
  bool get crashReportsEnabled => _crashReportsEnabled;

  /// True once the SDK is set up with a project token.
  bool get isConfigured => _configured;

  /// Host the SDK reports to, or null when not configured.
  String? get host => _host;

  /// Reads the stored preferences and sets up the SDK. Call once, before
  /// [runApp], after the app's `.env` file has been loaded.
  Future<void> initialize() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _analyticsEnabled = _prefs!.getBool(_analyticsKey) ?? true;
      _crashReportsEnabled = _prefs!.getBool(_crashReportsKey) ?? true;
    } catch (_) {
      // Defaults above still apply.
    }

    final token = _readEnv('POSTHOG_API_KEY');
    if (token == null) {
      debugPrint('[Analytics] POSTHOG_API_KEY is not set; analytics and crash '
          'reporting stay off.');
      notifyListeners();
      return;
    }

    final host = _readEnv('POSTHOG_HOST') ?? _defaultHost;
    try {
      final config = PostHogConfig(token);
      config.host = host;
      config.debug = kDebugMode;
      // Lifecycle events are captured explicitly below so the analytics
      // opt-out is honoured without tearing the SDK down.
      config.captureApplicationLifecycleEvents = false;
      await Posthog().setup(config);
      _configured = true;
      _host = host;
      capture('app_opened', {'platform': defaultTargetPlatform.name});
    } catch (error) {
      debugPrint('[Analytics] PostHog setup failed: $error');
    }
    notifyListeners();
  }

  /// Links subsequent events to the signed-in account, then reports who is
  /// using the app. Identifiers only — no names, emails or business data.
  void identifyUser(String userId, {Map<String, Object>? properties}) {
    if (!_configured || !_analyticsEnabled) return;
    unawaited(
      Posthog()
          .identify(userId: userId, userProperties: properties)
          .catchError((Object error) {
        debugPrint('[Analytics] identify failed: $error');
      }),
    );
  }

  /// Detaches the current identity, e.g. after signing out.
  void resetUser() {
    if (!_configured) return;
    unawaited(Posthog().reset().catchError((Object error) {
      debugPrint('[Analytics] reset failed: $error');
    }));
  }

  void capture(String event, [Map<String, Object>? properties]) {
    if (!_configured || !_analyticsEnabled) return;
    unawaited(
      Posthog()
          .capture(eventName: event, properties: properties)
          .catchError((Object error) {
        debugPrint('[Analytics] capture "$event" failed: $error');
      }),
    );
  }

  /// Sends an exception to PostHog error tracking when crash reports are on.
  void captureError(Object error, StackTrace? stackTrace,
      {bool fatal = false}) {
    if (!_configured || !_crashReportsEnabled) return;
    unawaited(
      Posthog().captureException(
        error: error,
        stackTrace: stackTrace,
        properties: {
          'fatal': fatal,
          'platform': defaultTargetPlatform.name,
        },
      ).catchError((Object sendError) {
        debugPrint('[Analytics] exception report failed: $sendError');
      }),
    );
  }

  Future<void> setAnalyticsEnabled(bool enabled) async {
    if (_analyticsEnabled == enabled) return;
    _analyticsEnabled = enabled;
    notifyListeners();
    await _writeBool(_analyticsKey, enabled);
    if (enabled) capture('analytics_opted_in');
  }

  Future<void> setCrashReportsEnabled(bool enabled) async {
    if (_crashReportsEnabled == enabled) return;
    _crashReportsEnabled = enabled;
    notifyListeners();
    await _writeBool(_crashReportsKey, enabled);
  }

  Future<void> _writeBool(String key, bool value) async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {
      // Best-effort; the in-memory choice still applies for this session.
    }
  }

  String? _readEnv(String key) {
    try {
      final raw = dotenv.maybeGet(key);
      final trimmed = raw?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (_) {
      return null;
    }
  }
}
