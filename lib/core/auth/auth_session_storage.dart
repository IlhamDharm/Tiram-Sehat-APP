import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'auth_session.dart';

const String kAuthSessionPrefsKey = 'tiram_auth_session_v1';
const String kOnboardingSeenPrefsKey = 'tiram_onboarding_seen_v1';

/// Kontrak penyimpanan sesi login dan status onboarding.
abstract class AuthSessionStorage {
  PersistedAuthSession? loadSession();

  Future<void> saveSession(PersistedAuthSession session);

  Future<void> clearSession();

  bool isOnboardingSeen();

  Future<void> markOnboardingSeen();
}

/// Implementasi persisten berbasis [SharedPreferences].
class SharedPreferencesAuthSessionStorage implements AuthSessionStorage {
  final SharedPreferences _prefs;

  SharedPreferencesAuthSessionStorage(this._prefs);

  @override
  PersistedAuthSession? loadSession() {
    final raw = _prefs.getString(kAuthSessionPrefsKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return PersistedAuthSession.tryFromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveSession(PersistedAuthSession session) async {
    await _prefs.setString(kAuthSessionPrefsKey, jsonEncode(session.toJson()));
    await _prefs.setBool(kOnboardingSeenPrefsKey, true);
  }

  @override
  Future<void> clearSession() async {
    await _prefs.remove(kAuthSessionPrefsKey);
  }

  @override
  bool isOnboardingSeen() {
    return _prefs.getBool(kOnboardingSeenPrefsKey) ?? false;
  }

  @override
  Future<void> markOnboardingSeen() async {
    await _prefs.setBool(kOnboardingSeenPrefsKey, true);
  }
}

/// Implementasi in-memory untuk pengujian widget/unit dan fallback default.
class MemoryAuthSessionStorage implements AuthSessionStorage {
  PersistedAuthSession? _session;
  bool _onboardingSeen;

  MemoryAuthSessionStorage({
    PersistedAuthSession? initialSession,
    bool initialOnboardingSeen = false,
  }) : _session = initialSession,
       _onboardingSeen = initialOnboardingSeen;

  @override
  PersistedAuthSession? loadSession() => _session;

  @override
  Future<void> saveSession(PersistedAuthSession session) async {
    _session = session;
    _onboardingSeen = true;
  }

  @override
  Future<void> clearSession() async {
    _session = null;
  }

  @override
  bool isOnboardingSeen() => _onboardingSeen;

  @override
  Future<void> markOnboardingSeen() async {
    _onboardingSeen = true;
  }
}
