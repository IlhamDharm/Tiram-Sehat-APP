import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tiram_sehat/core/network/api_client.dart';
import 'package:tiram_sehat/core/network/api_providers.dart';
import 'package:tiram_sehat/core/theme/app_theme.dart';
import 'package:tiram_sehat/features/harvest/data/datasources/harvest_local_datasource.dart';
import 'package:tiram_sehat/features/harvest/data/datasources/harvest_remote_datasource.dart';
import 'package:tiram_sehat/features/harvest/data/repositories/harvest_repository.dart';
import 'package:tiram_sehat/features/harvest/domain/models/harvest_entry.dart';
import 'package:tiram_sehat/features/harvest/harvest_screen.dart';
import 'package:tiram_sehat/features/harvest/presentation/providers/harvest_provider.dart';

class _InMemoryHarvestDataSource extends HarvestLocalDataSource {
  final List<HarvestEntry> entries;
  _InMemoryHarvestDataSource(this.entries);

  @override
  List<HarvestEntry> getHistory() => List.of(entries);
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('HarvestScreen beralih tab dan menampilkan Riwayat & Kas',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: HarvestScreen()),
        ),
      ),
    );

    // Tab default: Catat Panen
    expect(find.text('Catat Panen'), findsOneWidget);
    expect(find.text('Riwayat & Kas'), findsOneWidget);
    expect(find.text('Simpan Data Panen'), findsOneWidget);

    // Pindah ke tab Riwayat & Kas
    await tester.tap(find.text('Riwayat & Kas'));
    await tester.pumpAndSettle();

    expect(find.text('TOTAL PANEN'), findsOneWidget);
    expect(find.text('TOTAL PENJUALAN'), findsOneWidget);
    expect(find.text('Catatan Riwayat Petik & Kas'), findsOneWidget);

    // Kembali ke Catat Panen
    await tester.tap(find.text('Catat Panen'));
    await tester.pumpAndSettle();
    expect(find.text('Simpan Data Panen'), findsOneWidget);

    // Isi berat panen agar tombol simpan aktif lalu simpan data dan pastikan berpindah ke Riwayat & Kas
    await tester.enterText(
      find.byKey(const ValueKey('harvest-weight-input')),
      '12.5',
    );
    await tester.pump();
    await tester.tap(find.text('Simpan Data Panen'));
    await tester.pumpAndSettle();

    expect(find.text('Catatan Riwayat Petik & Kas'), findsOneWidget);

    // Buka bottom sheet sortir
    expect(find.text('Terbaru'), findsOneWidget);
    await tester.tap(find.text('Terbaru'));
    await tester.pumpAndSettle();

    expect(find.text('Urutkan Riwayat'), findsOneWidget);
    expect(find.text('Omzet Terbesar'), findsOneWidget);
    expect(find.text('Bobot Terbanyak'), findsOneWidget);

    // Pilih Omzet Terbesar
    await tester.tap(find.text('Omzet Terbesar'));
    await tester.pumpAndSettle();

    // Verifikasi label tombol berubah jadi Omzet Terbesar
    expect(find.text('Omzet Terbesar'), findsOneWidget);
  });

  test('isHarvestDateInFuture menolak tanggal besok dan mengizinkan hari ini/kemarin', () {
    final now = DateTime(2026, 12, 12, 21, 30);
    expect(isHarvestDateInFuture(DateTime(2026, 12, 16), now: now), isTrue);
    expect(isHarvestDateInFuture(DateTime(2026, 12, 13, 0, 1), now: now), isTrue);
    expect(isHarvestDateInFuture(DateTime(2026, 12, 12, 23, 59), now: now), isFalse);
    expect(isHarvestDateInFuture(DateTime(2026, 12, 11), now: now), isFalse);
  });

  testWidgets('Riwayat & Kas mendukung edit dan hapus catatan panen (sinkron API)',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final initialId = 'harvest-uuid-1';
    String? patchedPath;
    String? deletedPath;

    final mockHttp = MockClient((req) async {
      if (req.method == 'GET' && req.url.path == '/api/v1/harvests') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': initialId,
                'harvested_at': now.toIso8601String(),
                'weight_kg': 10.0,
                'price_per_kg': 14000,
                'gross_income': 140000,
                'note': 'catatan awal',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.method == 'PATCH' && req.url.path == '/api/v1/harvests/$initialId') {
        patchedPath = req.url.path;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final weight = (body['weight_kg'] as num).toDouble();
        final price = (body['price_per_kg'] as num).toInt();
        return http.Response(
          jsonEncode({
            'data': {
              'id': initialId,
              'harvested_at': body['harvested_at'],
              'weight_kg': weight,
              'price_per_kg': price,
              'gross_income': (weight * price).round(),
              'note': (body['note'] as String).isEmpty ? null : body['note'],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.method == 'DELETE' && req.url.path == '/api/v1/harvests/$initialId') {
        deletedPath = req.url.path;
        return http.Response('', 204);
      }
      return http.Response(jsonEncode({'data': {}}), 200);
    });

    final api = ApiClient(baseUrl: 'http://localhost:8000', client: mockHttp)
      ..setToken('jwt-token');
    final repo = HarvestRepository(
      _InMemoryHarvestDataSource([]),
      HarvestRemoteDataSource(api),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          harvestRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: HarvestScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Pindah ke tab Riwayat & Kas
    await tester.tap(find.text('Riwayat & Kas'));
    await tester.pumpAndSettle();

    expect(find.text('catatan awal'), findsOneWidget);
    expect(find.text('Rp 140.000'), findsWidgets);

    // Uji Edit
    await tester.tap(find.byKey(Key('edit-harvest-$initialId')));
    await tester.pumpAndSettle();

    expect(find.text('Ubah Catatan Panen'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('edit-harvest-weight-input')),
      '15',
    );
    await tester.enterText(
      find.byKey(const Key('edit-harvest-note-input')),
      'sudah dikoreksi',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-edit-harvest-button')));
    await tester.pumpAndSettle();

    expect(patchedPath, '/api/v1/harvests/$initialId');
    expect(find.text('sudah dikoreksi'), findsOneWidget);
    expect(find.text('Rp 210.000'), findsWidgets);

    // Uji Hapus
    await tester.tap(find.byKey(Key('delete-harvest-$initialId')));
    await tester.pumpAndSettle();

    expect(find.text('Hapus Catatan Panen?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-delete-harvest-button')));
    await tester.pumpAndSettle();

    expect(deletedPath, '/api/v1/harvests/$initialId');
    expect(find.text('Belum ada catatan panen.'), findsOneWidget);
  });
}
