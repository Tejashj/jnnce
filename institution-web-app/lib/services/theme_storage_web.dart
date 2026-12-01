// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

const String _kThemeStorageKey = 'pharmalead_theme_mode';

String? loadSavedThemeModeName() {
  try {
    return html.window.localStorage[_kThemeStorageKey];
  } catch (_) {
    return null;
  }
}

void saveThemeModeName(String modeName) {
  try {
    html.window.localStorage[_kThemeStorageKey] = modeName;
  } catch (_) {}
}
