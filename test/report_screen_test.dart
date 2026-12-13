import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tiram_sehat/core/format/format_helper.dart';
import 'package:tiram_sehat/features/harvest/data/datasources/harvest_local_datasource.dart';
import 'package:tiram_sehat/features/harvest/data/repositories/harvest_repository.dart';
import 'package:tiram_sehat/features/harvest/domain/models/harvest_entry.dart';
import 'package:tiram_sehat/features/harvest/presentation/providers/harvest_provider.dart';
import 'package:tiram_sehat/features/home/data/models/home_summary.dart';
import 'package:tiram_sehat/features/home/presentation/providers/home_provider.dart';
import 'package:tiram_sehat/features/report/presentation/providers/report_provider.dart';
import 'package:tiram_sehat/features/report/report_screen.dart';

class _MemoryHarvestRepo extends HarvestRepository {
  final List<HarvestEntry> items;
  _MemoryHarvestRepo(this.items) : super(HarvestLocalDataSource());

  @override
  List<HarvestEntry> getHistory() => items;

  @override
  Future<List<HarvestEntry>?> fetchRemoteHistory({String? kumbungId}) async => items;
}

void main() {
  test('FormatHelper.rupiahSingkat abbreviates rb, jt, and M properly', () {
    expect(FormatHelper.rupiahSingkat(500), 'Rp 500');
    expect(FormatHelper.rupiahSingkat(15000), 'Rp 15 rb');
    expect(FormatHelper.rupiahSingkat(25500), 'Rp 25,5 rb');
    expect(FormatHelper.rupiahSingkat(367500), 'Rp 367,5 rb');
    expect(FormatHelper.rupiahSingkat(1000000), 'Rp 1 jt');
    expect(FormatHelper.rupiahSingkat(1500000), 'Rp 1,5 jt');
    expect(FormatHelper.rupiahSingkat(2172000), 'Rp 2,17 jt');
    expect(FormatHelper.rupiahSingkat(18250000), 'Rp 18,3 jt');
    expect(FormatHelper.rupiahSingkat(105000000), 'Rp 105 jt');
    expect(FormatHelper.rupiahSingkat(1200000000), 'Rp 1,2 M');

    expect(FormatHelper.rupiahPerKgSingkat(15000), 'Rp 15 rb /Kg');
  });

  testWidgets('ReportScreen renders title, segmented tabs, and all report cards', (tester) async {
    const emptySummary = HomeSummary(
      date: '2026-12-07',
      todayKg: 0,
      todayIncome: 0,
      deltaPct: 0,
      kumbungName: 'Kumbung...',
      totalKumbungBaglogs: 0,
      activeBaglogs: 0,
      healthyBaglogs: 0,
      contaminatedBaglogs: 0,
      baglogBreakdown: {},
      selfCheck: SelfCheckSummary(checked: 0, target: 100),
      recentHarvests: [],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          homeSummaryProvider.overrideWith((ref) async => emptySummary),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ReportScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Title
    expect(find.text('Evaluasi & Laporan'), findsOneWidget);

    // Verify Segmented Tabs
    expect(find.text('Minggu Ini'), findsOneWidget);
    expect(find.text('Bulan Ini'), findsOneWidget);
    expect(find.text('Tahun Ini'), findsOneWidget);

    // Verify Weekly Metric Tiles (from harvest accumulation)
    expect(find.text('Total Panen Minggu Ini'), findsOneWidget);
    expect(find.text('Penghasilan Minggu Ini'), findsOneWidget);

    // Verify SectionCards
    expect(find.text('Tingkat Keberhasilan Panen'), findsOneWidget);
    expect(find.text('Akumulasi Pekan Ini'), findsOneWidget);
    expect(find.text('Total Pemasukan Panen'), findsOneWidget);
    expect(find.text('Estimasi Kerugian Baglog'), findsOneWidget);

    // Verify Batch Card & Action Button
    expect(find.text('Batch Panen K-04 Margomulyo'), findsNothing);
    expect(find.text('Unduh Rekap Laporan Resmi (PDF)'), findsOneWidget);

    // Switch to Bulan Ini tab
    await tester.tap(find.text('Bulan Ini'));
    await tester.pumpAndSettle();

    expect(find.text('Total Panen Bulan Ini'), findsOneWidget);
    expect(find.text('Penghasilan Bulan Ini'), findsOneWidget);
    expect(find.text('Akumulasi Bulan Ini'), findsOneWidget);

    // Default kosong menghasilkan 0 Kg, Rp 0, 0.0%, dan baglog 0
    expect(find.text('0,0'), findsOneWidget);
    expect(find.text('Rp 0'), findsAtLeastNWidgets(2));
    expect(find.text('0.0%'), findsOneWidget);
    expect(find.text('0,0%'), findsOneWidget);
    expect(find.text('0 baglog'), findsOneWidget);
  });

  test('Rasio persen panen mingguan, bulanan, dan tahunan dibagi periode sebelumnya', () {
    final anchor = DateTime(2026, 12, 9); // Rabu
    final entries = [
      // Minggu ini: 30 Kg; Minggu lalu: 20 Kg -> 150.0%
      HarvestEntry(dateTime: DateTime(2026, 12, 8), weightKg: 30, pricePerKg: 15000),
      HarvestEntry(dateTime: DateTime(2026, 12, 2), weightKg: 20, pricePerKg: 15000),
      // Bulan lalu (Nov 2026): 100 Kg -> Bulan ini 50/100 = 50.0%
      HarvestEntry(dateTime: DateTime(2026, 11, 15), weightKg: 100, pricePerKg: 15000),
      // Tahun lalu (2025): 300 Kg -> Tahun ini 150/300 = 50.0%
      HarvestEntry(dateTime: DateTime(2025, 6, 10), weightKg: 300, pricePerKg: 15000),
    ];

    final container = ProviderContainer(
      overrides: [
        harvestRepositoryProvider.overrideWithValue(_MemoryHarvestRepo(entries)),
        selectedReportDateProvider.overrideWith((ref) => anchor),
      ],
    );
    addTearDown(container.dispose);

    final weekly = container.read(weeklyHarvestReportProvider);
    final monthly = container.read(monthlyHarvestReportProvider);
    final yearly = container.read(yearlyHarvestReportProvider);

    expect(weekly.deltaPct, closeTo(150.0, 0.01));
    expect(weekly.deltaPctText, '150.0%');
    expect(monthly.deltaPct, closeTo(50.0, 0.01));
    expect(monthly.deltaPctText, '50.0%');
    expect(yearly.deltaPct, closeTo(50.0, 0.01));
    expect(yearly.deltaPctText, '50.0%');
  });

  test('Report menghitung rasio penjualan & siklus naik/turun per pembeli', () {
    final anchor = DateTime(2026, 12, 9); // Minggu 6 Des - Sab 12 Des 2026
    final entries = [
      // Minggu ini: Tengkulak Margo 30 Kg (naik dari 20 Kg = +50%), SPPG 10 Kg (turun dari 20 Kg = -50%)
      HarvestEntry(
        dateTime: DateTime(2026, 12, 8),
        transactionType: HarvestTransactionType.sale,
        buyer: 'Tengkulak Margo',
        weightKg: 30,
        pricePerKg: 15000,
      ),
      HarvestEntry(
        dateTime: DateTime(2026, 12, 8),
        transactionType: HarvestTransactionType.sale,
        buyer: 'SPPG',
        weightKg: 10,
        pricePerKg: 12000,
      ),
      // Minggu lalu (29 Nov - 5 Des 2026): masing-masing 20 Kg
      HarvestEntry(
        dateTime: DateTime(2026, 12, 2),
        transactionType: HarvestTransactionType.sale,
        buyer: 'Tengkulak Margo',
        weightKg: 20,
        pricePerKg: 15000,
      ),
      HarvestEntry(
        dateTime: DateTime(2026, 12, 2),
        transactionType: HarvestTransactionType.sale,
        buyer: 'SPPG',
        weightKg: 20,
        pricePerKg: 12000,
      ),
    ];

    final container = ProviderContainer(
      overrides: [
        harvestRepositoryProvider.overrideWithValue(_MemoryHarvestRepo(entries)),
        selectedReportDateProvider.overrideWith((ref) => anchor),
      ],
    );
    addTearDown(container.dispose);

    final weekly = container.read(weeklyHarvestReportProvider);
    expect(weekly.buyerStats.length, 2);

    final margo = weekly.buyerStats[0];
    expect(margo.buyerName, 'Tengkulak Margo');
    expect(margo.shareRatio, closeTo(0.75, 0.001));
    expect(margo.trendDirection, BuyerTrendDirection.up);
    expect(margo.trendLabel, 'Naik +50,0%');

    final sppg = weekly.buyerStats[1];
    expect(sppg.buyerName, 'SPPG');
    expect(sppg.shareRatio, closeTo(0.25, 0.001));
    expect(sppg.trendDirection, BuyerTrendDirection.down);
    expect(sppg.trendLabel, 'Turun -50,0%');
  });
}
