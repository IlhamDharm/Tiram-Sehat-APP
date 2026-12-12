import 'package:shared_preferences/shared_preferences.dart';
import '../auth/auth_session.dart';
import 'tour_id.dart';

/// Versi skema penyimpanan tour. Naikkan jika ada fitur baru yang perlu
/// memicu ulang panduan secara selektif atau global.
const String kFeatureTourVersion = 'v1';

/// Membentuk kunci penyimpanan deterministik per user, role, dan tourId.
String buildTourStorageKey({
  required String userId,
  required UserRole role,
  required TourId tourId,
}) {
  final normalizedUser = userId.trim().isEmpty ? 'guest' : userId.trim();
  return 'feature_tour_$kFeatureTourVersion::$normalizedUser::${role.apiValue}::${tourId.storageKey}';
}

String _userRolePrefix({
  required String userId,
  required UserRole role,
}) {
  final normalizedUser = userId.trim().isEmpty ? 'guest' : userId.trim();
  return 'feature_tour_$kFeatureTourVersion::$normalizedUser::${role.apiValue}::';
}

/// Kontrak penyimpanan status penyelesaian Feature Tour.
abstract class TourStorage {
  bool isCompleted({
    required String userId,
    required UserRole role,
    required TourId tourId,
  });

  Future<void> markCompleted({
    required String userId,
    required UserRole role,
    required TourId tourId,
  });

  Future<void> resetTour({
    required String userId,
    required UserRole role,
    required TourId tourId,
  });

  Future<void> resetAllForUser({
    required String userId,
    required UserRole role,
  });
}

/// Implementasi persisten berbasis [SharedPreferences].
class SharedPreferencesTourStorage implements TourStorage {
  final SharedPreferences _prefs;

  SharedPreferencesTourStorage(this._prefs);

  @override
  bool isCompleted({
    required String userId,
    required UserRole role,
    required TourId tourId,
  }) {
    final key = buildTourStorageKey(
      userId: userId,
      role: role,
      tourId: tourId,
    );
    return _prefs.getBool(key) ?? false;
  }

  @override
  Future<void> markCompleted({
    required String userId,
    required UserRole role,
    required TourId tourId,
  }) async {
    final key = buildTourStorageKey(
      userId: userId,
      role: role,
      tourId: tourId,
    );
    await _prefs.setBool(key, true);
  }

  @override
  Future<void> resetTour({
    required String userId,
    required UserRole role,
    required TourId tourId,
  }) async {
    final key = buildTourStorageKey(
      userId: userId,
      role: role,
      tourId: tourId,
    );
    await _prefs.remove(key);
  }

  @override
  Future<void> resetAllForUser({
    required String userId,
    required UserRole role,
  }) async {
    final prefix = _userRolePrefix(userId: userId, role: role);
    final keysToRemove = _prefs
        .getKeys()
        .where((key) => key.startsWith(prefix))
        .toList();
    for (final key in keysToRemove) {
      await _prefs.remove(key);
    }
  }
}

/// Implementasi in-memory untuk pengujian widget/unit dan fallback default.
class MemoryTourStorage implements TourStorage {
  final Set<String> _completed;

  MemoryTourStorage([Set<String>? initialCompleted])
      : _completed = {...?initialCompleted};

  Set<String> get completedKeys => Set.unmodifiable(_completed);

  @override
  bool isCompleted({
    required String userId,
    required UserRole role,
    required TourId tourId,
  }) {
    final key = buildTourStorageKey(
      userId: userId,
      role: role,
      tourId: tourId,
    );
    return _completed.contains(key);
  }

  @override
  Future<void> markCompleted({
    required String userId,
    required UserRole role,
    required TourId tourId,
  }) async {
    final key = buildTourStorageKey(
      userId: userId,
      role: role,
      tourId: tourId,
    );
    _completed.add(key);
  }

  @override
  Future<void> resetTour({
    required String userId,
    required UserRole role,
    required TourId tourId,
  }) async {
    final key = buildTourStorageKey(
      userId: userId,
      role: role,
      tourId: tourId,
    );
    _completed.remove(key);
  }

  @override
  Future<void> resetAllForUser({
    required String userId,
    required UserRole role,
  }) async {
    final prefix = _userRolePrefix(userId: userId, role: role);
    _completed.removeWhere((key) => key.startsWith(prefix));
  }
}
