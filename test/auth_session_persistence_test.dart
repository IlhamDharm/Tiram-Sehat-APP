import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tiram_sehat/core/auth/auth_session.dart';
import 'package:tiram_sehat/core/auth/auth_session_storage.dart';
import 'package:tiram_sehat/core/network/api_client.dart';
import 'package:tiram_sehat/core/network/api_providers.dart';
import 'package:tiram_sehat/features/auth/login_screen.dart';
import 'package:tiram_sehat/features/auth/onboarding_screen.dart';
import 'package:tiram_sehat/features/shell/app_shell.dart';
import 'package:tiram_sehat/main.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('SharedPreferencesAuthSessionStorage', () {
    test('menyimpan dan memuat sesi online dengan daftar kumbung', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = SharedPreferencesAuthSessionStorage(prefs);

      const user = AuthUser(
        id: 'u-1',
        name: 'Budi Petani',
        farmerId: 'P-01',
        role: UserRole.petani,
        activeKumbungId: 'k-2',
        kumbungs: [
          KumbungInfo(id: 'k-1', code: 'A', name: 'Kumbung A'),
          KumbungInfo(
            id: 'k-2',
            code: 'B',
            name: 'Kumbung B',
            isPrimary: true,
          ),
        ],
      );

      await storage.saveSession(
        const PersistedAuthSession(
          accessToken: 'acc-123',
          refreshToken: 'ref-456',
          user: user,
          activeKumbungId: 'k-2',
        ),
      );

      final loaded = storage.loadSession();
      expect(loaded, isNotNull);
      expect(loaded!.accessToken, 'acc-123');
      expect(loaded.refreshToken, 'ref-456');
      expect(loaded.isOffline, isFalse);
      expect(loaded.activeKumbungId, 'k-2');
      expect(loaded.user.id, 'u-1');
      expect(loaded.user.name, 'Budi Petani');
      expect(loaded.user.role, UserRole.petani);
      expect(loaded.user.kumbungs.length, 2);
      expect(storage.isOnboardingSeen(), isTrue);
    });

    test('menyimpan dan memuat sesi offline tanpa token', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = SharedPreferencesAuthSessionStorage(prefs);

      const user = AuthUser(
        id: 'offline-user',
        name: 'Petani',
        role: UserRole.petani,
      );

      await storage.saveSession(
        const PersistedAuthSession(user: user, isOffline: true),
      );

      final loaded = storage.loadSession();
      expect(loaded, isNotNull);
      expect(loaded!.isOffline, isTrue);
      expect(loaded.accessToken, isNull);
      expect(loaded.refreshToken, isNull);
      expect(loaded.user.id, 'offline-user');
    });

    test('clearSession menghapus sesi tetapi mempertahankan status onboardingSeen',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = SharedPreferencesAuthSessionStorage(prefs);

      await storage.saveSession(
        const PersistedAuthSession(
          accessToken: 'acc-123',
          refreshToken: 'ref-456',
          user: AuthUser(id: 'u-1', name: 'Siti', role: UserRole.pengelola),
        ),
      );
      expect(storage.loadSession(), isNotNull);
      expect(storage.isOnboardingSeen(), isTrue);

      await storage.clearSession();
      expect(storage.loadSession(), isNull);
      expect(storage.isOnboardingSeen(), isTrue);
    });

    test('JSON rusak atau sesi tanpa token mengembalikan null', () async {
      SharedPreferences.setMockInitialValues({
        kAuthSessionPrefsKey: '{not-valid-json',
      });
      final prefs = await SharedPreferences.getInstance();
      final storage = SharedPreferencesAuthSessionStorage(prefs);
      expect(storage.loadSession(), isNull);

      await prefs.setString(
        kAuthSessionPrefsKey,
        jsonEncode({
          'user': {'id': 'u-1', 'name': 'Tanpa Token', 'role': 'petani'},
          'is_offline': false,
        }),
      );
      expect(storage.loadSession(), isNull);
    });

    test('markOnboardingSeen menandai onboarding telah dilihat', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = SharedPreferencesAuthSessionStorage(prefs);

      expect(storage.isOnboardingSeen(), isFalse);
      await storage.markOnboardingSeen();
      expect(storage.isOnboardingSeen(), isTrue);
    });
  });

  group('ApiClient auto-refresh pada HTTP 401', () {
    test('me-refresh token saat 401 dan mengulang permintaan satu kali dengan token baru',
        () async {
      int refreshCalls = 0;
      final sentAuthHeaders = <String?>[];

      final client = ApiClient(
        baseUrl: 'http://example.test',
        onRefreshToken: () async {
          refreshCalls++;
          return 'new-access-token';
        },
        client: MockClient((request) async {
          sentAuthHeaders.add(request.headers['Authorization']);
          if (request.headers['Authorization'] == 'Bearer expired-token') {
            return http.Response(
              '{"error":{"code":"UNAUTHENTICATED","message":"Token expired"}}',
              401,
            );
          }
          return http.Response('{"data":{"ok":true}}', 200);
        }),
      );
      client.setToken('expired-token');

      final res = await client.get('/api/v1/protected');

      expect(refreshCalls, 1);
      expect(sentAuthHeaders, [
        'Bearer expired-token',
        'Bearer new-access-token',
      ]);
      expect(res.error, isNull);
      expect((res.data as Map<String, dynamic>)['ok'], isTrue);
      expect(client.accessToken, 'new-access-token');
    });

    test('tidak memanggil onRefreshToken saat retryOnUnauthorized: false',
        () async {
      int refreshCalls = 0;

      final client = ApiClient(
        baseUrl: 'http://example.test',
        onRefreshToken: () async {
          refreshCalls++;
          return 'new-access-token';
        },
        client: MockClient((_) async {
          return http.Response(
            '{"error":{"code":"UNAUTHENTICATED","message":"Unauthorized"}}',
            401,
          );
        }),
      );
      client.setToken('existing-token');

      final res = await client.post(
        '/api/v1/auth/login',
        body: {'identifier': '0812', 'pin': '1234'},
        retryOnUnauthorized: false,
      );

      expect(refreshCalls, 0);
      expect(res.error?.code, 'UNAUTHENTICATED');
    });

    test('tidak melakukan loop tanpa batas jika percobaan ulang tetap mengembalikan 401',
        () async {
      int requestCalls = 0;
      int refreshCalls = 0;

      final client = ApiClient(
        baseUrl: 'http://example.test',
        onRefreshToken: () async {
          refreshCalls++;
          return 'still-rejected-token';
        },
        client: MockClient((_) async {
          requestCalls++;
          return http.Response(
            '{"error":{"code":"UNAUTHENTICATED","message":"Still unauthorized"}}',
            401,
          );
        }),
      );
      client.setToken('old-token');

      final res = await client.get('/api/v1/protected');

      expect(refreshCalls, 1);
      expect(requestCalls, 2);
      expect(res.error?.code, 'UNAUTHENTICATED');
    });
  });

  group('AuthSessionManager', () {
    test('permintaan refresh bersamaan digabung menjadi satu HTTP call dan menyimpan sesi baru',
        () async {
      final storage = MemoryAuthSessionStorage();
      final container = ProviderContainer(
        overrides: [
          authSessionStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      const initialUser = AuthUser(
        id: 'u-1',
        name: 'Pak Pengelola',
        role: UserRole.pengelola,
        activeKumbungId: 'k-2',
        kumbungs: [
          KumbungInfo(id: 'k-1', code: 'A', name: 'Kumbung A', isPrimary: true),
          KumbungInfo(id: 'k-2', code: 'B', name: 'Kumbung B'),
        ],
      );

      final manager = container.read(authSessionManagerProvider);
      await manager.saveOnlineSession(
        accessToken: 'old-access',
        refreshToken: 'old-refresh',
        user: initialUser,
      );

      int refreshHttpCount = 0;
      final completer = Completer<http.Response>();
      final refreshClient = ApiClient(
        baseUrl: 'http://example.test',
        client: MockClient((request) async {
          refreshHttpCount++;
          expect(request.url.path, '/api/v1/auth/refresh');
          expect(jsonDecode(request.body), {'refresh_token': 'old-refresh'});
          return completer.future;
        }),
      );

      final f1 = manager.refreshAccessToken(refreshClient: refreshClient);
      final f2 = manager.refreshAccessToken(refreshClient: refreshClient);

      completer.complete(
        http.Response(
          jsonEncode({
            'data': {
              'access_token': 'fresh-access',
              'refresh_token': 'fresh-refresh',
              'user': {
                'id': 'u-1',
                'name': 'Pak Pengelola',
                'role': 'officer',
                'active_kumbung_id': 'k-1',
                'kumbungs': [
                  {
                    'id': 'k-1',
                    'code': 'A',
                    'name': 'Kumbung A',
                    'is_primary': true,
                  },
                  {
                    'id': 'k-2',
                    'code': 'B',
                    'name': 'Kumbung B',
                    'is_primary': false,
                  },
                ],
              },
            },
          }),
          200,
        ),
      );

      final results = await Future.wait([f1, f2]);
      expect(results, ['fresh-access', 'fresh-access']);
      expect(refreshHttpCount, 1);
      expect(container.read(authTokenProvider), 'fresh-access');
      expect(container.read(refreshTokenProvider), 'fresh-refresh');
      expect(container.read(activeKumbungIdProvider), 'k-2');
      expect(container.read(sessionExpiredProvider), isFalse);
      expect(storage.loadSession()?.accessToken, 'fresh-access');
      expect(storage.loadSession()?.refreshToken, 'fresh-refresh');
    });

    test('kegagalan jaringan saat refresh mempertahankan sesi lokal dan tidak menandai kedaluwarsa',
        () async {
      final storage = MemoryAuthSessionStorage();
      final container = ProviderContainer(
        overrides: [
          authSessionStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      const user = AuthUser(id: 'u-1', name: 'Budi', role: UserRole.petani);
      final manager = container.read(authSessionManagerProvider);
      await manager.saveOnlineSession(
        accessToken: 'acc-1',
        refreshToken: 'ref-1',
        user: user,
      );

      final offlineRefreshClient = ApiClient(
        baseUrl: 'http://example.test',
        client: MockClient((request) async {
          throw http.ClientException('Network unreachable', request.url);
        }),
      );

      final token = await manager.refreshAccessToken(
        refreshClient: offlineRefreshClient,
      );

      expect(token, isNull);
      expect(container.read(authTokenProvider), 'acc-1');
      expect(container.read(refreshTokenProvider), 'ref-1');
      expect(container.read(currentUserProvider)?.id, 'u-1');
      expect(container.read(sessionExpiredProvider), isFalse);
      expect(storage.loadSession(), isNotNull);
    });

    test('penolakan 401 saat refresh menghapus sesi persisten dan menandai sessionExpiredProvider',
        () async {
      final storage = MemoryAuthSessionStorage();
      final container = ProviderContainer(
        overrides: [
          authSessionStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      const user = AuthUser(id: 'u-1', name: 'Budi', role: UserRole.petani);
      final manager = container.read(authSessionManagerProvider);
      await manager.saveOnlineSession(
        accessToken: 'acc-1',
        refreshToken: 'revoked-refresh',
        user: user,
      );

      final rejectedClient = ApiClient(
        baseUrl: 'http://example.test',
        client: MockClient((_) async {
          return http.Response(
            '{"error":{"code":"UNAUTHENTICATED","message":"Refresh token tidak valid"}}',
            401,
          );
        }),
      );

      final token = await manager.refreshAccessToken(
        refreshClient: rejectedClient,
      );

      expect(token, isNull);
      expect(container.read(authTokenProvider), isNull);
      expect(container.read(refreshTokenProvider), isNull);
      expect(container.read(currentUserProvider), isNull);
      expect(container.read(sessionExpiredProvider), isTrue);
      expect(storage.loadSession(), isNull);
    });
  });

  group('TiramSehatApp rute awal', () {
    testWidgets('langsung menampilkan AppShell saat hasSavedSession: true',
        (WidgetTester tester) async {
      const savedUser = AuthUser(
        id: 'u-1',
        name: 'Budi Petani',
        role: UserRole.petani,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWith((ref) => savedUser),
          ],
          child: const TiramSehatApp(
            hasSavedSession: true,
            onboardingSeen: true,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(AppShell), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(OnboardingScreen), findsNothing);
    });

    testWidgets('menampilkan LoginScreen saat hasSavedSession: false dan onboardingSeen: true',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: TiramSehatApp(
            hasSavedSession: false,
            onboardingSeen: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 3500));

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(AppShell), findsNothing);
    });

    testWidgets('menampilkan OnboardingScreen saat hasSavedSession: false dan onboardingSeen: false',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: TiramSehatApp(
            hasSavedSession: false,
            onboardingSeen: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 3500));

      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(AppShell), findsNothing);
    });
  });
}
