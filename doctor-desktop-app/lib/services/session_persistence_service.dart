import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class SessionPersistenceService {
  static const String _sessionKey = 'pharmalead_doctor_session_v1';

  Future<void> saveSession(Map<String, dynamic> payload) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionKey, jsonEncode(payload));
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> loadSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_sessionKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> updateFields(Map<String, dynamic> patch) async {
    final existing = await loadSession() ?? <String, dynamic>{};
    existing.addAll(patch);
    await saveSession(existing);
  }

  Future<void> clearSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_sessionKey);
    } catch (_) {}
  }
}
