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

  testWidgets(
      'Transaksi memisahkan Catat Panen (Kg), Penjualan multi-buyer dengan limit stok, dan Riwayat & Kas',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          harvestRepositoryProvider.overrideWithValue(
            HarvestRepository(_InMemoryHarvestDataSource([])),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: HarvestScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Tab default Catat Panen hanya mencatat Kg panen
    expect(find.text('Transaksi'), findsOneWidget);
    expect(find.text('Catat Panen'), findsOneWidget);
    expect(find.text('Penjualan'), findsOneWidget);
    expect(find.text('Riwayat & Kas'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('harvest-weight-input')),
      '50',
    );
    await tester.pump();
    expect(find.text('+ 50,0 Kg masuk ke stok panen'), findsOneWidget);

    await tester.tap(find.byKey(const Key('save-harvest-button')));
    await tester.pumpAndSettle();

    // Otomatis berpindah ke tab Penjualan dengan stok 50,0 Kg tersedia
    expect(find.byKey(const Key('sale-stock-summary-card')), findsOneWidget);
    expect(find.text('50,0 Kg'), findsWidgets);

    // Quick price hanya 14k, 15k, 16k (tanpa 10k / 12k)
    expect(find.text('14k'), findsOneWidget);
    expect(find.text('15k'), findsOneWidget);
    expect(find.text('16k'), findsOneWidget);
    expect(find.text('10k'), findsNothing);
    expect(find.text('12k'), findsNothing);

    // 2. Penjualan #1: Tengkulak Margo 20 Kg @ Rp 15.000
    await tester.enterText(find.byKey(const Key('sale-weight-input')), '20');
    await tester.pump();
    expect(find.text('Rp 300.000'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('save-sale-button')));
    await tester.tap(find.byKey(const Key('save-sale-button')));
    await tester.pumpAndSettle();

    // Sisa stok kini 30,0 Kg; masih di tab Penjualan untuk buyer berikutnya
    expect(find.text('Total Panen: 50,0 Kg • Terjual: 20,0 Kg'), findsOneWidget);

    // 3. Penjualan #2: Pilih SPPG via Dropdown -> 10 Kg @ Rp 12.000
    await tester.ensureVisible(find.byKey(const Key('sale-buyer-dropdown')));
    await tester.tap(find.byKey(const Key('sale-buyer-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SPPG').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('sale-weight-input')), '10');
    await tester.pump();
    expect(find.text('Rp 120.000'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('save-sale-button')));
    await tester.tap(find.byKey(const Key('save-sale-button')));
    await tester.pumpAndSettle();

    // Sisa stok 20,0 Kg -> coba input 25 Kg (melebihi sisa stok!) harus memunculkan error
    await tester.enterText(find.byKey(const Key('sale-weight-input')), '25');
    await tester.pump();
    expect(find.textContaining('Melebihi sisa stok panen'), findsOneWidget);

    // 4. Penjualan #3: Pilih Pasar via Dropdown -> 20 Kg @ Rp 10.000 -> stok habis terjual
    await tester.ensureVisible(find.byKey(const Key('sale-buyer-dropdown')));
    await tester.tap(find.byKey(const Key('sale-buyer-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pasar').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('sale-weight-input')), '20');
    await tester.pump();
    expect(find.text('Rp 200.000'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('save-sale-button')));
    await tester.tap(find.byKey(const Key('save-sale-button')));
    await tester.pumpAndSettle();

    // Di Riwayat & Kas: Total Panen tetap 50,0 Kg, Kas Masuk = Rp 620.000, dan Pie Chart Pembeli tampil
    expect(find.text('Catatan Riwayat Petik & Kas'), findsOneWidget);
    expect(find.text('Hasil & Rasio per Pembeli'), findsOneWidget);
    expect(find.byKey(const Key('buyer-pie-chart')), findsOneWidget);
    expect(find.text('40,0%'), findsWidgets); // Tengkulak Margo & Pasar @ 20/50
    expect(find.text('20,0%'), findsOneWidget); // SPPG @ 10/50
    expect(find.text('TOTAL PANEN'), findsOneWidget);
    expect(find.text('TOTAL PENJUALAN'), findsOneWidget);
    expect(find.text('Rp 620.000'), findsNWidgets(2));
    expect(find.text('Sisa stok: 0,0 Kg'), findsOneWidget);

    // Uji pilih buyer di Pie Chart legend -> lainnya abu-abu & riwayat otomatis terfilter
    await tester.ensureVisible(find.byKey(const Key('buyer-legend-SPPG')));
    await tester.tap(find.byKey(const Key('buyer-legend-SPPG')));
    await tester.pumpAndSettle();
    expect(find.text('1 Entri tercatat'), findsOneWidget);

    // Ketuk lagi legend SPPG untuk melepas filter (atau pakai dropdown)
    await tester.tap(find.byKey(const Key('buyer-legend-SPPG')));
    await tester.pumpAndSettle();
    expect(find.text('4 Entri tercatat'), findsOneWidget);

    // Uji Filter Dropdown Pembeli di Riwayat & Kas
    await tester.ensureVisible(
      find.byKey(const Key('history-buyer-filter-dropdown')),
    );
    await tester.tap(find.byKey(const Key('history-buyer-filter-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pembeli: SPPG').last);
    await tester.pumpAndSettle();
    expect(find.text('1 Entri tercatat'), findsOneWidget);

    // Kembalikan ke Semua Pembeli
    await tester.tap(find.byKey(const Key('history-buyer-filter-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Semua Pembeli / Tengkulak').last);
    await tester.pumpAndSettle();
    expect(find.text('4 Entri tercatat'), findsOneWidget);

    // Uji Sortir
    await tester.ensureVisible(find.text('Terbaru'));
    await tester.tap(find.text('Terbaru'));
    await tester.pumpAndSettle();
    expect(find.text('Urutkan Riwayat'), findsOneWidget);
    await tester.tap(find.text('Omzet Terbesar'));
    await tester.pumpAndSettle();
    expect(find.text('Omzet Terbesar'), findsOneWidget);
  });

  test('isHarvestDateInFuture menolak tanggal besok dan mengizinkan hari ini/kemarin', () {
    final now = DateTime(2026, 12, 13, 20, 30);
    expect(isHarvestDateInFuture(DateTime(2026, 12, 16), now: now), isTrue);
    expect(isHarvestDateInFuture(DateTime(2026, 12, 14, 0, 1), now: now), isTrue);
    expect(isHarvestDateInFuture(DateTime(2026, 12, 13, 23, 59), now: now), isFalse);
    expect(isHarvestDateInFuture(DateTime(2026, 12, 12), now: now), isFalse);
  });

  testWidgets('Riwayat & Kas mendukung edit dan hapus catatan transaksi (sinkron API)',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    const harvestId = 'harvest-uuid-1';
    const saleId = 'sale-uuid-1';
    String? patchedPath;
    String? deletedPath;

    final mockHttp = MockClient((req) async {
      if (req.method == 'GET' && req.url.path == '/api/v1/harvests') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': harvestId,
                'harvested_at': now.toIso8601String(),
                'transaction_type': 'panen',
                'buyer_name': null,
                'weight_kg': 30.0,
                'price_per_kg': 0,
                'gross_income': 0,
                'note': 'petik pagi',
              },
              {
                'id': saleId,
                'harvested_at': now.toIso8601String(),
                'transaction_type': 'penjualan',
                'buyer_name': 'SPPG',
                'weight_kg': 10.0,
                'price_per_kg': 12000,
                'gross_income': 120000,
                'note': 'catatan awal',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (req.method == 'PATCH' && req.url.path == '/api/v1/harvests/$saleId') {
        patchedPath = req.url.path;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['transaction_type'], 'penjualan');
        final weight = (body['weight_kg'] as num).toDouble();
        final price = (body['price_per_kg'] as num).toInt();
        return http.Response(
          jsonEncode({
            'data': {
              'id': saleId,
              'harvested_at': body['harvested_at'],
              'transaction_type': 'penjualan',
              'buyer_name': body['buyer_name'],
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
      if (req.method == 'DELETE' && req.url.path == '/api/v1/harvests/$saleId') {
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

    await tester.tap(find.text('Riwayat & Kas'));
    await tester.pumpAndSettle();

    expect(find.text('catatan awal'), findsOneWidget);
    expect(find.text('Rp 120.000'), findsWidgets);

    // Uji Edit penjualan (mengubah buyer ke Pasar, berat 15 Kg, catatan baru)
    await tester.ensureVisible(find.byKey(const Key('edit-harvest-$saleId')));
    await tester.tap(find.byKey(const Key('edit-harvest-$saleId')));
    await tester.pumpAndSettle();

    expect(find.text('Ubah Catatan Penjualan'), findsOneWidget);
    await tester.tap(find.byKey(const Key('edit-harvest-buyer-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pasar').last);
    await tester.pumpAndSettle();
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

    expect(patchedPath, '/api/v1/harvests/$saleId');
    expect(find.text('sudah dikoreksi'), findsOneWidget);
    expect(find.text('Rp 180.000'), findsWidgets);

    // Uji Hapus penjualan
    await tester.ensureVisible(find.byKey(const Key('delete-harvest-$saleId')));
    await tester.tap(find.byKey(const Key('delete-harvest-$saleId')));
    await tester.pumpAndSettle();

    expect(find.text('Hapus Transaksi?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-delete-harvest-button')));
    await tester.pumpAndSettle();

    expect(deletedPath, '/api/v1/harvests/$saleId');
    expect(find.text('sudah dikoreksi'), findsNothing);
    expect(find.text('Sisa stok: 30,0 Kg'), findsOneWidget);
  });
}
