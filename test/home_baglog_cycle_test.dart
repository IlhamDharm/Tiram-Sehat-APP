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
import 'package:tiram_sehat/features/harvest/data/repositories/harvest_repository.dart';
import 'package:tiram_sehat/features/harvest/presentation/providers/harvest_provider.dart';
import 'package:tiram_sehat/features/history/domain/models/history_item.dart';
import 'package:tiram_sehat/features/history/presentation/providers/history_provider.dart';
import 'package:tiram_sehat/features/home/data/datasources/home_remote_datasource.dart';
import 'package:tiram_sehat/features/home/data/models/home_summary.dart';
import 'package:tiram_sehat/features/home/home_screen.dart';
import 'package:tiram_sehat/features/home/presentation/providers/home_provider.dart';
import 'package:tiram_sehat/features/scan/domain/models/scan_result.dart';

class _FakeHomeRemoteDataSource extends HomeRemoteDataSource {
  int serverTotal;
  final int serverTreatable;
  final int serverDiscarded;
  int serverSelfCheckChecked;
  int serverSelfCheckTarget;
  int? lastPatchedTotal;
  int? lastPatchedSelfCheckTarget;

  _FakeHomeRemoteDataSource({
    this.serverTotal = 1000,
    this.serverTreatable = 15,
    this.serverDiscarded = 5,
    this.serverSelfCheckChecked = 20,
    this.serverSelfCheckTarget = 100,
  }) : super(ApiClient(baseUrl: 'http://localhost:8000'));

  HomeSummary _build() {
    final healthy =
        (serverTotal - serverTreatable - serverDiscarded).clamp(0, serverTotal);
    return HomeSummary(
      date: '2026-11-30',
      todayKg: 20.0,
      todayIncome: 300000,
      deltaPct: 0.0,
      kumbungId: 'a0000000-0000-0000-0000-000000000001',
      kumbungName: 'Kumbung Blok A',
      totalKumbungBaglogs: serverTotal,
      activeBaglogs: healthy,
      healthyBaglogs: healthy,
      contaminatedBaglogs: serverTreatable + serverDiscarded,
      baglogBreakdown: {
        'sehat': healthy,
        'bisa_diobati': serverTreatable,
        'dibuang': serverDiscarded,
      },
      selfCheck: SelfCheckSummary(
        checked: serverSelfCheckChecked,
        target: serverSelfCheckTarget,
      ),
      recentHarvests: const [],
    );
  }

  @override
  Future<HomeSummary> getSummary({DateTime? date, String? kumbungId}) async =>
      _build();

  @override
  Future<HomeSummary> updateBaglogTotal({
    required int totalBaglog,
    String? kumbungId,
  }) async {
    lastPatchedTotal = totalBaglog;
    serverTotal = totalBaglog;
    return _build();
  }

  @override
  Future<HomeSummary> updateSelfCheckTarget({
    required int target,
    String? kumbungId,
  }) async {
    lastPatchedSelfCheckTarget = target;
    serverSelfCheckTarget = target;
    return _build();
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('HomeSummary & Baglog Cycle Logic', () {
    test('fromJson membaca total_kumbung_baglogs dan menghitung rasio terhadap stok awal',
        () {
      final summary = HomeSummary.fromJson({
        'date': '2026-11-30',
        'today_kg': 24.5,
        'today_income': 367500,
        'delta_pct': 10.0,
        'kumbung_id': 'a0000000-0000-0000-0000-000000000001',
        'kumbung_name': 'Kumbung Blok A',
        'total_kumbung_baglogs': 1000,
        'active_baglogs': 980,
        'healthy_baglogs': 980,
        'contaminated_baglogs': 20,
        'baglog_breakdown': {
          'sehat': 980,
          'bisa_diobati': 15,
          'dibuang': 5,
        },
        'self_check': {'checked': 50, 'target': 100},
        'recent_harvests': [],
      });

      expect(summary.totalKumbungBaglogs, 1000);
      expect(summary.activeBaglogs, 980);
      expect(summary.healthyBaglogs, 980);
      expect(summary.treatableBaglogs, 15);
      expect(summary.discardedBaglogs, 5);
      expect(summary.healthRatio, closeTo(0.98, 0.0001));
    });

    test('computeHistoryCycleCounts menghitung Bisa Diobati & Afkir/Dibuang dari riwayat',
        () {
      final items = [
        const HistoryItem(
          id: 'scan-1',
          name: 'Green Mold',
          badge: 'Bisa Diobati',
          tone: 'warning',
          when: 'Hari ini',
          rack: 'Rak Kumbung A-01',
          col: 1,
          category: HistorySectionCategory.actionRequired,
        ),
        const HistoryItem(
          id: 'scan-2',
          name: 'Black Mold',
          badge: 'Harus Dibuang',
          tone: 'danger',
          when: 'Hari ini',
          rack: 'Rak Kumbung A-01',
          col: 2,
          category: HistorySectionCategory.actionRequired,
        ),
        const HistoryItem(
          id: 'uuid-3',
          name: 'Black Mold',
          badge: 'Telah Dibuang',
          tone: 'danger',
          when: 'Kemarin',
          rack: 'Rak Kumbung B-04',
          col: 3,
          category: HistorySectionCategory.archived,
        ),
        const HistoryItem(
          id: 'uuid-4',
          name: 'Green Mold (Pulih)',
          badge: 'Selesai Diobati',
          tone: 'success',
          when: 'Kemarin',
          rack: 'Rak Kumbung B-04',
          col: 4,
          category: HistorySectionCategory.recovered,
        ),
        const HistoryItem(
          id: 'scan-5',
          name: 'Baglog Sehat',
          badge: 'Sehat',
          tone: 'success',
          when: 'Hari ini',
          rack: 'Rak Kumbung B-04',
          col: 5,
          category: HistorySectionCategory.recovered,
        ),
      ];

      final all = computeHistoryCycleCounts(items);
      expect(all.treatable, 1);
      expect(all.discarded, 2);

      final localOnly = computeHistoryCycleCounts(items, onlyUnsyncedLocal: true);
      expect(localOnly.treatable, 1);
      expect(localOnly.discarded, 1);
    });

    test('countTodayHistoryChecks menghitung cek hari ini dari createdAt maupun when',
        () {
      final today = DateTime(2026, 12, 12, 14, 0);
      final yesterday = DateTime(2026, 12, 11, 14, 0);
      final items = [
        HistoryItem(
          id: 'scan-today',
          name: 'Baglog Sehat',
          badge: 'Sehat',
          tone: 'success',
          when: '12 Des, 14:00 WIB',
          rack: '1-1-A-1',
          col: 1,
          category: HistorySectionCategory.recovered,
          createdAt: today,
        ),
        HistoryItem(
          id: 'manual-yesterday',
          name: 'Green Mold',
          badge: 'Bisa Diobati',
          tone: 'warning',
          when: '11 Des, 14:00 WIB',
          rack: '1-1-A-2',
          col: 2,
          category: HistorySectionCategory.actionRequired,
          createdAt: yesterday,
        ),
        const HistoryItem(
          id: 'scan-hari-ini-fallback',
          name: 'Black Mold',
          badge: 'Harus Dibuang',
          tone: 'danger',
          when: 'Hari ini, 08:30',
          rack: '1-1-A-3',
          col: 3,
          category: HistorySectionCategory.actionRequired,
        ),
      ];

      expect(countTodayHistoryChecks(items, today: today), 2);
      expect(
        countTodayHistoryChecks(items, today: today, onlyUnsyncedLocal: true),
        2,
      );
    });

    test('HomeRemoteDataSource mengirim PATCH /api/v1/home/self-check-target',
        () async {
      String? patchedMethod;
      int? patchedTarget;

      final mockHttp = MockClient((req) async {
        if (req.url.path == '/api/v1/home/self-check-target') {
          patchedMethod = req.method;
          final parsed = jsonDecode(req.body) as Map<String, dynamic>;
          patchedTarget = (parsed['target'] as num).toInt();
        }
        return http.Response(
          jsonEncode({
            'data': {
              'date': '2026-12-12',
              'today_kg': 0.0,
              'today_income': 0,
              'delta_pct': 0.0,
              'kumbung_name': 'Kumbung Blok A',
              'total_kumbung_baglogs': 1000,
              'active_baglogs': 998,
              'healthy_baglogs': 998,
              'contaminated_baglogs': 2,
              'baglog_breakdown': {'sehat': 998, 'bisa_diobati': 2, 'dibuang': 0},
              'self_check': {'checked': 3, 'target': patchedTarget ?? 100},
              'recent_harvests': [],
            }
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = ApiClient(baseUrl: 'http://localhost:8000', client: mockHttp)
        ..setToken('jwt-token');
      final ds = HomeRemoteDataSource(api);

      final updated = await ds.updateSelfCheckTarget(target: 50);
      expect(patchedMethod, 'PATCH');
      expect(patchedTarget, 50);
      expect(updated.selfCheck.checked, 3);
      expect(updated.selfCheck.target, 50);
    });

    test('HomeRemoteDataSource mengirim PATCH /api/v1/home/baglog-total', () async {
      int serverTotal = 1000;
      String? patchedMethod;
      int? patchedBodyTotal;

      final mockHttp = MockClient((req) async {
        if (req.url.path == '/api/v1/home/baglog-total') {
          patchedMethod = req.method;
          final parsed = jsonDecode(req.body) as Map<String, dynamic>;
          patchedBodyTotal = (parsed['total_baglog'] as num).toInt();
          serverTotal = patchedBodyTotal!;
        }
        final healthy = serverTotal - 10;
        return http.Response(
          jsonEncode({
            'data': {
              'date': '2026-11-30',
              'today_kg': 20.0,
              'today_income': 300000,
              'delta_pct': 0.0,
              'kumbung_name': 'Kumbung Blok A',
              'total_kumbung_baglogs': serverTotal,
              'active_baglogs': healthy,
              'healthy_baglogs': healthy,
              'contaminated_baglogs': 10,
              'baglog_breakdown': {
                'sehat': healthy,
                'bisa_diobati': 6,
                'dibuang': 4,
              },
              'self_check': {'checked': 0, 'target': 100},
              'recent_harvests': [],
            }
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = ApiClient(baseUrl: 'http://localhost:8000', client: mockHttp)
        ..setToken('jwt-token');
      final ds = HomeRemoteDataSource(api);

      final updated = await ds.updateBaglogTotal(totalBaglog: 2500);
      expect(patchedMethod, 'PATCH');
      expect(patchedBodyTotal, 2500);
      expect(updated.totalKumbungBaglogs, 2500);
      expect(updated.activeBaglogs, 2490);
    });
  });

  group('HomeScreen Ringkasan Siklus Baglog Widget Tests', () {
    testWidgets('mengatur total baglog kumbung lewat modal menyegarkan backend dan UI',
        (tester) async {
      final fakeDs = _FakeHomeRemoteDataSource(
        serverTotal: 1000,
        serverTreatable: 15,
        serverDiscarded: 5,
      );
      final fakeClient = ApiClient(baseUrl: 'http://localhost:8000')
        ..setToken('test-jwt-token');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(fakeClient),
            authTokenProvider.overrideWith((ref) => 'test-jwt-token'),
            harvestRepositoryProvider.overrideWithValue(
              HarvestRepository(HarvestLocalDataSource()),
            ),
            homeRemoteDataSourceProvider.overrideWithValue(fakeDs),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: HomeScreen()),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Awal: 1000 stok awal - 15 diobati - 5 dibuang = 980 sehat produktif (98.0%)
      expect(find.text('Ringkasan Siklus Baglog'), findsOneWidget);
      expect(find.text('TOTAL BAGLOG AWAL'), findsOneWidget);
      expect(find.text('1.000'), findsOneWidget);
      expect(find.text('980'), findsOneWidget);
      expect(find.text('15'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('98.0%'), findsOneWidget);

      // Buka modal atur total baglog
      await tester.tap(find.byKey(const Key('edit_kumbung_total_button')));
      await tester.pumpAndSettle();

      expect(find.text('Atur Total Baglog Kumbung'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('total_baglog_input')), '2000');
      await tester.pump();

      expect(find.text('1.980 (99.0%)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('save_kumbung_total_button')));
      await tester.pumpAndSettle();

      expect(fakeDs.lastPatchedTotal, 2000);
      expect(find.text('2.000'), findsOneWidget);
      expect(find.text('1.980'), findsOneWidget);
      expect(find.text('99.0%'), findsOneWidget);
    });

    testWidgets('penambahan & penanganan riwayat scan langsung mengubah angka di Beranda',
        (tester) async {
      final fakeDs = _FakeHomeRemoteDataSource(
        serverTotal: 500,
        serverTreatable: 0,
        serverDiscarded: 0,
      );

      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            harvestRepositoryProvider.overrideWithValue(
              HarvestRepository(HarvestLocalDataSource()),
            ),
            homeRemoteDataSourceProvider.overrideWithValue(fakeDs),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return MaterialApp(
                theme: AppTheme.light,
                home: const Scaffold(body: HomeScreen()),
              );
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('500'), findsNWidgets(2));
      expect(find.text('100.0%'), findsOneWidget);

      // Tambah scan lokal treatable & must_discard
      container.read(historyControllerProvider.notifier).addFromScan(
            const ScanResult(
              id: 'scan-local-1',
              diagnosisName: 'Green Mold',
              scientificName: 'Trichoderma sp.',
              confidence: 0.91,
              infectionLocation: 'Leher',
              severity: ScanSeverity.treatable,
              steps: [],
              rack: 'Rak Kumbung A-01',
              column: 1,
              scannedAt: 'Hari ini, 09:00',
            ),
          );
      container.read(historyControllerProvider.notifier).addFromScan(
            const ScanResult(
              id: 'scan-local-2',
              diagnosisName: 'Black Mold',
              scientificName: 'Rhizopus sp.',
              confidence: 0.95,
              infectionLocation: 'Permukaan',
              severity: ScanSeverity.mustDiscard,
              steps: [],
              rack: 'Rak Kumbung A-01',
              column: 2,
              scannedAt: 'Hari ini, 09:05',
            ),
          );

      await tester.pumpAndSettle();

      // 500 - 1 treatable - 1 mustDiscard = 498 sehat produktif
      expect(find.text('500'), findsOneWidget);
      expect(find.text('498'), findsOneWidget);
      expect(find.text('1'), findsNWidgets(2));
      expect(find.text('99.6%'), findsOneWidget);

      // Tandai scan-local-1 selesai diobati -> kembali sehat -> 499 sehat produktif & 0 diobati
      final treatableItem = container
          .read(historyControllerProvider)
          .firstWhere((e) => e.id == 'scan-local-1');
      await container
          .read(historyControllerProvider.notifier)
          .markHandled(treatableItem);
      await tester.pumpAndSettle();

      expect(find.text('500'), findsOneWidget);
      expect(find.text('499'), findsOneWidget);
      expect(find.text('99.8%'), findsOneWidget);
      // Scan lokal hari ini juga menambah counter Pengecekan Mandiri Hari Ini (20 + 2 = 22)
      expect(find.text('22 dari 100 baglog dicek'), findsOneWidget);
      expect(find.text('22% Selesai'), findsOneWidget);
    });

    testWidgets('mengatur target pengecekan mandiri harian via modal memperbarui backend dan UI',
        (tester) async {
      final fakeDs = _FakeHomeRemoteDataSource(
        serverTotal: 500,
        serverTreatable: 0,
        serverDiscarded: 0,
        serverSelfCheckChecked: 10,
        serverSelfCheckTarget: 100,
      );
      final fakeClient = ApiClient(baseUrl: 'http://localhost:8000')
        ..setToken('test-jwt-token');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(fakeClient),
            authTokenProvider.overrideWith((ref) => 'test-jwt-token'),
            harvestRepositoryProvider.overrideWithValue(
              HarvestRepository(HarvestLocalDataSource()),
            ),
            homeRemoteDataSourceProvider.overrideWithValue(fakeDs),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: HomeScreen()),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Target: 100'), findsOneWidget);
      expect(find.text('10 dari 100 baglog dicek'), findsOneWidget);
      expect(find.text('10% Selesai'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('edit_self_check_target_button')),
      );
      await tester.tap(find.byKey(const Key('edit_self_check_target_button')));
      await tester.pumpAndSettle();

      expect(find.text('Atur Target Pengecekan Harian'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('self_check_target_input')),
        '50',
      );
      await tester.pump();
      expect(find.text('20% Selesai'), findsOneWidget);

      await tester.tap(find.byKey(const Key('save_self_check_target_button')));
      await tester.pumpAndSettle();

      expect(fakeDs.lastPatchedSelfCheckTarget, 50);
      expect(find.text('Target: 50'), findsOneWidget);
      expect(find.text('10 dari 50 baglog dicek'), findsOneWidget);
      expect(find.text('20% Selesai'), findsOneWidget);
    });
  });
}
