import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/theme_storage.dart';

ThemeMode parseThemeMode(String? raw) {
  switch (raw) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    case 'system':
      return ThemeMode.system;
    default:
      return ThemeMode.dark;
  }
}

String serializeThemeMode(ThemeMode mode) {
  switch (mode) {
    case ThemeMode.light:
      return 'light';
    case ThemeMode.dark:
      return 'dark';
    case ThemeMode.system:
      return 'system';
  }
}

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier([ThemeMode? initialMode])
      : super(initialMode ?? parseThemeMode(loadSavedThemeModeName()));

  void setThemeMode(ThemeMode mode) {
    if (state == mode) return;
    state = mode;
    saveThemeModeName(serializeThemeMode(mode));
  }

  void toggleLightDark(Brightness currentPlatformBrightness) {
    final isCurrentlyDark = state == ThemeMode.dark ||
        (state == ThemeMode.system && currentPlatformBrightness == Brightness.dark);
    setThemeMode(isCurrentlyDark ? ThemeMode.light : ThemeMode.dark);
  }
}

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>((ref) {
  return ThemeModeNotifier();
});
