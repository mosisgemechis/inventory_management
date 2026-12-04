import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'analytics_service.dart';

/// Owns the app's light/dark choice and remembers it across restarts.
class ThemeService extends ChangeNotifier {
  static const String _prefsKey = 'app_theme_mode';

  ThemeMode _themeMode = ThemeMode.light;
  ThemeMode get themeMode => _themeMode;

  SharedPreferences? _prefs;

  /// Loads the saved choice. Safe to call before [runApp]; any storage failure
  /// falls back to the light theme instead of blocking startup.
  Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      final stored = prefs.getString(_prefsKey);
      if (stored == ThemeMode.dark.name) {
        _themeMode = ThemeMode.dark;
      } else if (stored == ThemeMode.light.name) {
        _themeMode = ThemeMode.light;
      }
      if (stored != null) notifyListeners();
    } catch (_) {
      // Preferences unavailable: keep the default and carry on.
    }
  }

  void toggleTheme(bool isDark) {
    if (isDark && _themeMode == ThemeMode.dark) return;
    if (!isDark && _themeMode == ThemeMode.light) return;

    _themeMode = isDark ? ThemeMode.dark : ThemeMode.light;
    notifyListeners();
    AnalyticsService.instance.capture(
      'theme_changed',
      {'theme': _themeMode.name},
    );
    _persist();
  }

  Future<void> _persist() async {
    final mode = _themeMode.name;
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, mode);
    } catch (_) {
      // Persisting is best-effort; the in-memory choice still applies.
    }
  }
}
