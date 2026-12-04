import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/core/services/theme_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('defaults to the light theme when nothing is stored', () async {
    SharedPreferences.setMockInitialValues({});
    final service = ThemeService();
    await service.initialize();
    expect(service.themeMode, ThemeMode.light);
  });

  test('restores the saved dark theme on startup', () async {
    SharedPreferences.setMockInitialValues({'app_theme_mode': 'dark'});
    final service = ThemeService();
    await service.initialize();
    expect(service.themeMode, ThemeMode.dark);
  });

  test('writes the chosen theme so it survives a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final service = ThemeService();
    await service.initialize();
    service.toggleTheme(true);
    await pumpEventQueue();

    final restored = ThemeService();
    await restored.initialize();
    expect(restored.themeMode, ThemeMode.dark);

    restored.toggleTheme(false);
    await pumpEventQueue();
    final lightAgain = ThemeService();
    await lightAgain.initialize();
    expect(lightAgain.themeMode, ThemeMode.light);
  });
}
