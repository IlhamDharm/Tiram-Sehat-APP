import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/auth_session.dart';
import '../auth/auth_session_storage.dart';
import '../config/active_kumbung.dart';
import '../config/app_env.dart';
import 'api_client.dart';

/// Base URL backend FastAPI (diatur lewat file `.env` di root project,
/// atau override via `--dart-define=API_BASE_URL=...`).
String get kBackendBaseUrl => AppEnv.baseUrl;

List<String> get kBackendFallbackUrls => AppEnv.fallbackUrls;

/// Penyimpanan sesi persisten (di-override di `main.dart` memakai SharedPreferences).
final authSessionStorageProvider = Provider<AuthSessionStorage>(
  (ref) => MemoryAuthSessionStorage(),
);

/// Menandakan sesi berakhir karena refresh token ditolak oleh server (401).
final sessionExpiredProvider = StateProvider<bool>((ref) => false);

/// Token sesi aktif. Diisi saat login atau registrasi berhasil ke backend.
/// ApiClient otomatis memakai token ini pada header Authorization.
final authTokenProvider = StateProvider<String?>((ref) => null);
final refreshTokenProvider = StateProvider<String?>((ref) => null);
final activeKumbungProvider = StateProvider<ActiveKumbung>(
  (ref) => ActiveKumbung.defaultKumbung,
);

/// Informasi user yang sedang login (role Pengelola / Petani & daftar kumbung).
final currentUserProvider = StateProvider<AuthUser?>((ref) => null);

/// ID kumbung yang sedang dipilih/aktif di UI.
final activeKumbungIdProvider = StateProvider<String?>((ref) => null);

/// Role aktif saat ini. Default ke Pengelola jika sesi belum login (mode uji/demo).
final userRoleProvider = Provider<UserRole>((ref) {
  return ref.watch(currentUserProvider)?.role ?? UserRole.pengelola;
});

final authSessionManagerProvider = Provider<AuthSessionManager>(
  (ref) => AuthSessionManager(ref),
);

/// Mengelola penyimpanan sesi persisten dan refresh token JWT single-flight.
class AuthSessionManager {
  final Ref _ref;
  Future<String?>? _inFlightRefresh;

  AuthSessionManager(this._ref);

  Future<void> saveOnlineSession({
    required String accessToken,
    String? refreshToken,
    required AuthUser user,
    String? activeKumbungId,
    ActiveKumbung? activeKumbung,
  }) async {
    final normalizedAccess = accessToken.isNotEmpty ? accessToken : null;
    final normalizedRefresh =
        (refreshToken != null && refreshToken.isNotEmpty) ? refreshToken : null;
    final resolvedActiveId = activeKumbungId ?? user.activeKumbungId;

    _ref.read(sessionExpiredProvider.notifier).state = false;
    _ref.read(authTokenProvider.notifier).state = normalizedAccess;
    _ref.read(refreshTokenProvider.notifier).state = normalizedRefresh;
    _ref.read(currentUserProvider.notifier).state = user;
    _ref.read(activeKumbungIdProvider.notifier).state = resolvedActiveId;
    _ref.read(activeKumbungProvider.notifier).state =
        activeKumbung ??
        ActiveKumbung.fromAuthUser(user, activeKumbungId: resolvedActiveId);

    await _ref.read(authSessionStorageProvider).saveSession(
      PersistedAuthSession(
        accessToken: normalizedAccess,
        refreshToken: normalizedRefresh,
        user: user,
        activeKumbungId: resolvedActiveId,
        isOffline: false,
      ),
    );
  }

  Future<void> saveOfflineSession({required AuthUser user}) async {
    _ref.read(sessionExpiredProvider.notifier).state = false;
    _ref.read(authTokenProvider.notifier).state = null;
    _ref.read(refreshTokenProvider.notifier).state = null;
    _ref.read(currentUserProvider.notifier).state = user;
    _ref.read(activeKumbungIdProvider.notifier).state = user.activeKumbungId;
    _ref.read(activeKumbungProvider.notifier).state =
        ActiveKumbung.fromAuthUser(user);

    await _ref.read(authSessionStorageProvider).saveSession(
      PersistedAuthSession(
        user: user,
        activeKumbungId: user.activeKumbungId,
        isOffline: true,
      ),
    );
  }

  Future<void> updateUserSession(
    AuthUser user, {
    String? activeKumbungId,
    bool clearActiveKumbung = false,
  }) async {
    final nextActiveId =
        clearActiveKumbung ? null : (activeKumbungId ?? user.activeKumbungId);
    final updatedUser = user.copyWith(
      activeKumbungId: nextActiveId,
      clearActiveKumbung: clearActiveKumbung,
    );

    _ref.read(currentUserProvider.notifier).state = updatedUser;
    _ref.read(activeKumbungIdProvider.notifier).state = nextActiveId;
    _ref.read(activeKumbungProvider.notifier).state = ActiveKumbung.fromAuthUser(
      updatedUser,
      activeKumbungId: nextActiveId,
    );

    final accessToken = _ref.read(authTokenProvider);
    final refreshToken = _ref.read(refreshTokenProvider);
    final storage = _ref.read(authSessionStorageProvider);
    final isOffline = storage.loadSession()?.isOffline ?? false;

    if ((accessToken != null && accessToken.isNotEmpty) ||
        (refreshToken != null && refreshToken.isNotEmpty) ||
        isOffline) {
      await storage.saveSession(
        PersistedAuthSession(
          accessToken: accessToken,
          refreshToken: refreshToken,
          user: updatedUser,
          activeKumbungId: nextActiveId,
          isOffline: isOffline,
        ),
      );
    }
  }

  Future<void> clearSession() async {
    await _ref.read(authSessionStorageProvider).clearSession();
    _ref.read(authTokenProvider.notifier).state = null;
    _ref.read(refreshTokenProvider.notifier).state = null;
    _ref.read(currentUserProvider.notifier).state = null;
    _ref.read(activeKumbungIdProvider.notifier).state = null;
    _ref.read(activeKumbungProvider.notifier).state =
        ActiveKumbung.defaultKumbung;
  }

  Future<String?> refreshAccessToken({ApiClient? refreshClient}) async {
    final existing = _inFlightRefresh;
    if (existing != null) return existing;

    final future = _performRefresh(refreshClient: refreshClient);
    _inFlightRefresh = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightRefresh, future)) {
        _inFlightRefresh = null;
      }
    }
  }

  Future<String?> _performRefresh({ApiClient? refreshClient}) async {
    final refreshToken = _ref.read(refreshTokenProvider);
    if (refreshToken == null || refreshToken.isEmpty) {
      return null;
    }

    final client = refreshClient ??
        ApiClient(
          baseUrl: _ref.read(apiClientProvider).activeBaseUrl,
          fallbackBaseUrls: [kBackendBaseUrl, ...kBackendFallbackUrls],
        );

    try {
      final res = await client.post(
        '/api/v1/auth/refresh',
        body: {'refresh_token': refreshToken},
        retryOnUnauthorized: false,
      );

      if (res.error == null && res.data is Map<String, dynamic>) {
        final data = res.data as Map<String, dynamic>;
        final newAccess = data['access_token']?.toString();
        final rawNewRefresh = data['refresh_token']?.toString();
        final newRefresh = (rawNewRefresh != null && rawNewRefresh.isNotEmpty)
            ? rawNewRefresh
            : refreshToken;
        if (newAccess == null || newAccess.isEmpty) {
          return null;
        }

        final currentUser = _ref.read(currentUserProvider);
        final currentActiveId = _ref.read(activeKumbungIdProvider);
        final userJson = data['user'];
        final AuthUser? parsedUser = userJson is Map<String, dynamic>
            ? AuthUser.fromJson(userJson)
            : currentUser;

        if (parsedUser != null) {
          final String? preservedActiveId = (currentActiveId != null &&
                  currentActiveId.isNotEmpty &&
                  parsedUser.kumbungs.any((k) => k.id == currentActiveId))
              ? currentActiveId
              : parsedUser.activeKumbungId;

          final effectiveUser = parsedUser.copyWith(
            activeKumbungId: preservedActiveId,
            clearActiveKumbung: preservedActiveId == null,
          );
          await saveOnlineSession(
            accessToken: newAccess,
            refreshToken: newRefresh,
            user: effectiveUser,
            activeKumbungId: preservedActiveId,
            activeKumbung: ActiveKumbung.fromAuthUser(
              effectiveUser,
              activeKumbungId: preservedActiveId,
            ),
          );
        } else {
          _ref.read(sessionExpiredProvider.notifier).state = false;
          _ref.read(authTokenProvider.notifier).state = newAccess;
          _ref.read(refreshTokenProvider.notifier).state = newRefresh;
        }
        return newAccess;
      }

      final code = res.error?.code;
      if (code == 'UNAUTHENTICATED' || code == 'http_401') {
        await clearSession();
        _ref.read(sessionExpiredProvider.notifier).state = true;
      }
      return null;
    } catch (_) {
      // Koneksi gagal sementara tidak menghapus sesi lokal.
      return null;
    }
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  final isAuthenticated = ref.watch(
    authTokenProvider.select((t) => t != null && t.isNotEmpty),
  );
  final client = ApiClient(
    baseUrl: kBackendBaseUrl,
    fallbackBaseUrls: kBackendFallbackUrls,
    onRefreshToken: isAuthenticated
        ? () => ref.read(authSessionManagerProvider).refreshAccessToken()
        : null,
  );
  final initialToken = ref.read(authTokenProvider);
  if (initialToken != null && initialToken.isNotEmpty) {
    client.setToken(initialToken);
  }
  ref.listen<String?>(authTokenProvider, (_, next) {
    if (next != null && next.isNotEmpty) {
      client.setToken(next);
    } else {
      client.clearToken();
    }
  });
  return client;
});
