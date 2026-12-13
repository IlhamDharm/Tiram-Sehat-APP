import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tiram_sehat/core/auth/auth_session.dart';
import 'package:tiram_sehat/core/network/api_client.dart';
import 'package:tiram_sehat/core/network/api_providers.dart';
import 'package:tiram_sehat/core/theme/app_theme.dart';
import 'package:tiram_sehat/features/profile/manage_farmers_screen.dart';

List<KumbungInfo> _buildTenKumbungs() {
  return List<KumbungInfo>.generate(
    10,
    (i) => KumbungInfo(
      id: 'k-${i + 1}',
      code: 'K${i + 1}',
      name: 'Kumbung Blok ${i + 1}',
      isPrimary: i == 0,
    ),
  );
}

AuthUser _buildPengelola(List<KumbungInfo> kumbungs) {
  return AuthUser(
    id: 'mgr-1',
    name: 'Pak Budi Pengelola',
    role: UserRole.pengelola,
    activeKumbungId: kumbungs.first.id,
    kumbungs: kumbungs,
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
      'Modal Tambah Petani memakai dropdown multi-pilih untuk 10 kumbung dan mengirim kumbung_ids',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final kumbungs = _buildTenKumbungs();
    Map<String, dynamic>? postedBody;

    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      client: MockClient((req) async {
        if (req.method == 'GET' && req.url.path == '/api/v1/kumbungs/farmers') {
          return http.Response(
            jsonEncode({'data': []}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.method == 'POST' &&
            req.url.path == '/api/v1/kumbungs/farmers') {
          postedBody = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'data': {'id': 'f-new'}}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      }),
    )..setToken('fake-token');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _buildPengelola(kumbungs)),
          apiClientProvider.overrideWithValue(api),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const ManageFarmersScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tambah Petani'));
    await tester.pumpAndSettle();

    // Memakai dropdown, bukan FilterChip, dan mempertahankan tepat 3 TextField.
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byType(TextField), findsNWidgets(3));
    final trigger = find.byKey(const Key('kumbung-dropdown-trigger'));
    expect(trigger, findsOneWidget);
    expect(find.text('Kumbung Blok 1 (K1)'), findsOneWidget);

    // Buka dropdown dan verifikasi daftar dapat digulir hingga kumbung ke-10.
    await tester.tap(trigger);
    await tester.pumpAndSettle();

    final dropdownScrollable = find.descendant(
      of: find.byType(Scrollbar),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Kumbung Blok 10 (K10)'),
      80,
      scrollable: dropdownScrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('Kumbung Blok 10 (K10)'), findsOneWidget);

    // Pilih Kumbung Blok 10 sehingga menjadi 2 kumbung terpilih.
    await tester.tap(find.text('Kumbung Blok 10 (K10)'));
    await tester.pumpAndSettle();
    expect(find.text('Kumbung Blok 1 (K1) +1 lainnya'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Siti Rahma');
    await tester.enterText(fields.at(1), '081234567890');
    await tester.pump();

    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();

    expect(postedBody, isNotNull);
    expect(postedBody!['name'], 'Siti Rahma');
    expect(postedBody!['phone'], '081234567890');
    expect(
      postedBody!['kumbung_ids'] as List<dynamic>,
      unorderedEquals(['k-1', 'k-10']),
    );
  });

  testWidgets(
      'Modal Edit Akun Petani memakai dropdown multi-pilih untuk 10 kumbung dan mengirim kumbung_ids',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final kumbungs = _buildTenKumbungs();
    Map<String, dynamic>? patchedBody;

    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      client: MockClient((req) async {
        if (req.method == 'GET' && req.url.path == '/api/v1/kumbungs/farmers') {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 'f-1',
                  'name': 'Azenk',
                  'phone': '081234567899',
                  'farmer_id': 'P-01',
                  'is_active': true,
                  'kumbungs': [
                    {'id': 'k-1', 'code': 'K1', 'name': 'Kumbung Blok 1'},
                  ],
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.method == 'PATCH' &&
            req.url.path == '/api/v1/kumbungs/farmers/f-1') {
          patchedBody = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'data': {'id': 'f-1'}}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      }),
    )..setToken('fake-token');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _buildPengelola(kumbungs)),
          apiClientProvider.overrideWithValue(api),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const ManageFarmersScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    expect(find.byType(FilterChip), findsNothing);
    expect(find.byType(TextField), findsNWidgets(3));
    final trigger = find.byKey(const Key('kumbung-dropdown-trigger'));
    expect(trigger, findsOneWidget);
    expect(
      find.descendant(
        of: trigger,
        matching: find.text('Kumbung Blok 1 (K1)'),
      ),
      findsOneWidget,
    );

    // Buka dropdown dan tambah pilihan Kumbung Blok 3.
    await tester.tap(trigger);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kumbung Blok 3 (K3)'));
    await tester.pumpAndSettle();
    expect(find.text('Kumbung Blok 1 (K1) +1 lainnya'), findsOneWidget);

    await tester.tap(find.text('Simpan Perubahan'));
    await tester.pumpAndSettle();

    expect(patchedBody, isNotNull);
    expect(
      patchedBody!['kumbung_ids'] as List<dynamic>,
      unorderedEquals(['k-1', 'k-3']),
    );
  });
}
