import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tiram_sehat/core/auth/auth_session.dart';
import 'package:tiram_sehat/core/components/app_bottom_sheet.dart';
import 'package:tiram_sehat/core/network/api_client.dart';
import 'package:tiram_sehat/core/network/api_providers.dart';
import 'package:tiram_sehat/core/theme/app_theme.dart';
import 'package:tiram_sehat/core/tour/tour_content.dart';
import 'package:tiram_sehat/core/tour/tour_controller.dart';
import 'package:tiram_sehat/core/tour/tour_id.dart';
import 'package:tiram_sehat/core/tour/tour_storage.dart';
import 'package:tiram_sehat/features/harvest/data/datasources/harvest_local_datasource.dart';
import 'package:tiram_sehat/features/harvest/data/repositories/harvest_repository.dart';
import 'package:tiram_sehat/features/harvest/domain/models/harvest_entry.dart';
import 'package:tiram_sehat/features/harvest/presentation/providers/harvest_provider.dart';
import 'package:tiram_sehat/features/history/data/datasources/history_local_datasource.dart';
import 'package:tiram_sehat/features/history/domain/models/history_item.dart';
import 'package:tiram_sehat/features/history/history_detail_screen.dart';
import 'package:tiram_sehat/features/history/manual_inspection_screen.dart';
import 'package:tiram_sehat/features/history/presentation/providers/history_provider.dart';
import 'package:tiram_sehat/features/home/data/models/home_summary.dart';
import 'package:tiram_sehat/features/home/presentation/providers/home_provider.dart';
import 'package:tiram_sehat/features/profile/manage_farmers_screen.dart';
import 'package:tiram_sehat/features/scan/domain/models/scan_result.dart';
import 'package:tiram_sehat/features/scan/scan_screen.dart';
import 'package:tiram_sehat/features/scan/widgets/scan_result_sheet.dart';
import 'package:tiram_sehat/features/shell/app_shell.dart';

class _EmptyHistoryDataSource extends HistoryLocalDataSource {
  @override
  List<HistoryItem> getItems() => const [];
}

class _StaticHarvestRepo extends HarvestRepository {
  _StaticHarvestRepo() : super(HarvestLocalDataSource());

  @override
  List<HarvestEntry> getHistory() => <HarvestEntry>[];

  @override
  Future<List<HarvestEntry>?> fetchRemoteHistory({String? kumbungId}) async =>
      <HarvestEntry>[];
}

const _pengelolaUser = AuthUser(
  id: 'mgr-1',
  name: 'Pak Budi Pengelola',
  role: UserRole.pengelola,
  activeKumbungId: 'k-1',
  kumbungs: [
    KumbungInfo(id: 'k-1', code: 'A', name: 'Kumbung Blok A', isPrimary: true),
  ],
);

const _petaniUser = AuthUser(
  id: 'frm-1',
  name: 'Andi Petani',
  farmerId: 'P-01',
  role: UserRole.petani,
  activeKumbungId: 'k-1',
  kumbungs: [
    KumbungInfo(id: 'k-1', code: 'A', name: 'Kumbung Blok A', isPrimary: true),
  ],
);

const _sampleSummary = HomeSummary(
  date: '2026-12-07',
  todayKg: 14.5,
  todayIncome: 217500,
  deltaPct: 12,
  kumbungId: 'k-1',
  kumbungName: 'Kumbung Blok A',
  totalKumbungBaglogs: 1000,
  activeBaglogs: 980,
  healthyBaglogs: 980,
  contaminatedBaglogs: 20,
  baglogBreakdown: {'sehat': 980, 'bisa_diobati': 15, 'dibuang': 5},
  selfCheck: SelfCheckSummary(checked: 25, target: 100),
  recentHarvests: [],
);

Widget _buildShellApp({
  required AuthUser user,
  required MemoryTourStorage storage,
  ApiClient? apiClient,
}) {
  return ProviderScope(
    overrides: [
      tourStorageProvider.overrideWithValue(storage),
      tourAutoTriggerEnabledProvider.overrideWithValue(true),
      currentUserProvider.overrideWith((ref) => user),
      activeKumbungIdProvider.overrideWith((ref) => user.activeKumbungId),
      homeSummaryProvider.overrideWith((ref) async => _sampleSummary),
      historyLocalDataSourceProvider.overrideWithValue(
        _EmptyHistoryDataSource(),
      ),
      harvestRepositoryProvider.overrideWithValue(_StaticHarvestRepo()),
      if (apiClient != null) apiClientProvider.overrideWithValue(apiClient),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: const AppShell(),
    ),
  );
}

Future<void> _pumpPastTourDelay(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Feature Tour Role Differentiation & Persistence', () {
    testWidgets(
        'Pengelola melihat tour khusus Pengelola di Beranda dengan navigasi Lanjut, Kembali, Selesai',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = MemoryTourStorage();
      await tester.pumpWidget(_buildShellApp(user: _pengelolaUser, storage: storage));
      await _pumpPastTourDelay(tester);

      expect(find.text('Panduan Pengelola'), findsOneWidget);
      expect(find.text('Langkah 1 dari 5'), findsOneWidget);
      expect(find.text('Kelola & Pindah Kumbung'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Langkah 2 dari 5'), findsOneWidget);
      expect(find.text('Profil & Kelola Akun Petani'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Langkah 3 dari 5'), findsOneWidget);
      expect(find.text('Ringkasan Pendapatan Panen'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Langkah 4 dari 5'), findsOneWidget);
      expect(find.text('Atur Stok Awal Baglog'), findsOneWidget);

      // Uji tombol Kembali ke langkah 3
      await tester.tap(find.byKey(const ValueKey('tour_back_button')));
      await tester.pumpAndSettle();
      expect(find.text('Langkah 3 dari 5'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Langkah 5 dari 5'), findsOneWidget);
      expect(find.text('Scan Baglog & Menu Utama'), findsOneWidget);
      expect(find.text('Selesai'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();

      expect(find.text('Panduan Pengelola'), findsNothing);
      expect(
        storage.isCompleted(
          userId: _pengelolaUser.id,
          role: UserRole.pengelola,
          tourId: TourId.homeOverview,
        ),
        isTrue,
      );
    });

    testWidgets(
        'Petani melihat tour khusus Petani dan status tersimpan terpisah per role',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = MemoryTourStorage();
      await tester.pumpWidget(_buildShellApp(user: _petaniUser, storage: storage));
      await _pumpPastTourDelay(tester);

      expect(find.text('Panduan Petani'), findsOneWidget);
      expect(find.text('Langkah 1 dari 5'), findsOneWidget);
      expect(find.text('Pindah Kumbung Tugas'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Profil & Pengaturan Akun'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Pantau Hasil Panen Kumbung'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Target Cek Mandiri Harian'), findsOneWidget);
      expect(find.text('Atur Stok Awal Baglog'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
      await tester.pumpAndSettle();
      expect(find.text('Panduan Petani'), findsNothing);
      expect(
        storage.isCompleted(
          userId: _petaniUser.id,
          role: UserRole.petani,
          tourId: TourId.homeOverview,
        ),
        isTrue,
      );

      // Re-mount Petani yang sama -> tour tidak muncul lagi
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_buildShellApp(user: _petaniUser, storage: storage));
      await _pumpPastTourDelay(tester);
      expect(find.text('Panduan Petani'), findsNothing);

      // Switch ke Pengelola pada storage yang sama -> tour Pengelola tetap muncul
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_buildShellApp(user: _pengelolaUser, storage: storage));
      await _pumpPastTourDelay(tester);
      expect(find.text('Panduan Pengelola'), findsOneWidget);
    });
  });

  group('Contextual Lazy Walkthroughs (Tab & Fitur Tersembunyi)', () {
    testWidgets(
        'Pengelola memicu tour Buku Panen (Form & Riwayat), Laporan (PDF), dan Riwayat',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = MemoryTourStorage({
        buildTourStorageKey(
          userId: _pengelolaUser.id,
          role: UserRole.pengelola,
          tourId: TourId.homeOverview,
        ),
      });

      await tester.pumpWidget(_buildShellApp(user: _pengelolaUser, storage: storage));
      await _pumpPastTourDelay(tester);
      expect(find.text('Panduan Pengelola'), findsNothing);

      // 1. Buka Tab Transaksi -> Form Catat Panen, Penjualan & Riwayat Kas tour
      await tester.tap(find.text('Transaksi'));
      await _pumpPastTourDelay(tester);
      expect(find.text('Catat Panen, Penjualan & Riwayat Kas'), findsOneWidget);
      expect(find.text('Langkah 1 dari 4'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
      await tester.pumpAndSettle();

      // 2. Pindah ke sub-tab Riwayat & Kas -> Harvest History tour (2 langkah)
      await tester.tap(find.text('Riwayat & Kas'));
      await _pumpPastTourDelay(tester);
      expect(find.text('Ringkasan Total Panen & Kas'), findsOneWidget);
      expect(find.text('Langkah 1 dari 2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
      await tester.pumpAndSettle();

      // 3. Buka Tab Laporan -> Report tour (akhiri dengan PDF)
      await tester.tap(find.text('Laporan'));
      await _pumpPastTourDelay(tester);
      expect(find.text('Pilih Periode Laporan'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Unduh Laporan Resmi (PDF)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();

      // 4. Buka Tab Riwayat -> History tour
      await tester.tap(find.text('Riwayat'));
      await _pumpPastTourDelay(tester);
      expect(find.text('Cari & Filter Tanggal'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
      await tester.pumpAndSettle();

      expect(
        storage.isCompleted(
          userId: _pengelolaUser.id,
          role: UserRole.pengelola,
          tourId: TourId.harvestForm,
        ),
        isTrue,
      );
      expect(
        storage.isCompleted(
          userId: _pengelolaUser.id,
          role: UserRole.pengelola,
          tourId: TourId.harvestHistory,
        ),
        isTrue,
      );
      expect(
        storage.isCompleted(
          userId: _pengelolaUser.id,
          role: UserRole.pengelola,
          tourId: TourId.reportOverview,
        ),
        isTrue,
      );
      expect(
        storage.isCompleted(
          userId: _pengelolaUser.id,
          role: UserRole.pengelola,
          tourId: TourId.historyOverview,
        ),
        isTrue,
      );
    });

    testWidgets(
        'Petani memicu tour Buku Panen (Mode Lihat Saja) & Laporan (Mode Lihat Saja)',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = MemoryTourStorage({
        buildTourStorageKey(
          userId: _petaniUser.id,
          role: UserRole.petani,
          tourId: TourId.homeOverview,
        ),
      });

      await tester.pumpWidget(_buildShellApp(user: _petaniUser, storage: storage));
      await _pumpPastTourDelay(tester);

      await tester.tap(find.text('Transaksi'));
      await _pumpPastTourDelay(tester);
      expect(find.text('Mode Lihat Saja (Petani)'), findsOneWidget);
      expect(find.text('Langkah 1 dari 3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Laporan'));
      await _pumpPastTourDelay(tester);
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Mode Lihat Saja (Petani)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'Menu Profil -> Panduan Fitur Aplikasi mereset & memutar ulang tour Beranda',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = MemoryTourStorage({
        buildTourStorageKey(
          userId: _pengelolaUser.id,
          role: UserRole.pengelola,
          tourId: TourId.homeOverview,
        ),
        buildTourStorageKey(
          userId: _pengelolaUser.id,
          role: UserRole.pengelola,
          tourId: TourId.reportOverview,
        ),
      });

      await tester.pumpWidget(_buildShellApp(user: _pengelolaUser, storage: storage));
      await _pumpPastTourDelay(tester);
      expect(find.text('Panduan Pengelola'), findsNothing);

      // Pindah ke Laporan (yang juga sudah completed)
      await tester.tap(find.text('Laporan'));
      await _pumpPastTourDelay(tester);
      expect(find.text('Panduan Pengelola'), findsNothing);

      // Buka Menu Profil dan ketuk Panduan Fitur Aplikasi
      await tester.tap(find.byIcon(Icons.person_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Panduan Fitur Aplikasi'), findsOneWidget);

      await tester.tap(find.text('Panduan Fitur Aplikasi'));
      await _pumpPastTourDelay(tester);

      // Kembali ke Beranda dan tour langsung dimulai ulang
      expect(find.text('Panduan Pengelola'), findsOneWidget);
      expect(find.text('Kelola & Pindah Kumbung'), findsOneWidget);
      expect(
        storage.isCompleted(
          userId: _pengelolaUser.id,
          role: UserRole.pengelola,
          tourId: TourId.reportOverview,
        ),
        isFalse,
      );
    });
  });

  group('Secondary & Scan Feature Tours', () {
    testWidgets(
        'ManualInspectionScreen memicu tour kontekstual & tombol bantu (?) memutar ulang',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = MemoryTourStorage();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourStorageProvider.overrideWithValue(storage),
            tourAutoTriggerEnabledProvider.overrideWithValue(true),
            currentUserProvider.overrideWith((ref) => _petaniUser),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ManualInspectionScreen(),
          ),
        ),
      );
      await _pumpPastTourDelay(tester);

      expect(find.text('Isi Kode Lokasi Baglog'), findsOneWidget);
      expect(find.text('Langkah 1 dari 3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
      await tester.pumpAndSettle();
      expect(find.text('Isi Kode Lokasi Baglog'), findsNothing);

      // Ketuk ikon ? untuk memutar ulang tour halaman
      await tester.tap(find.byIcon(Icons.help_outline_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Isi Kode Lokasi Baglog'), findsOneWidget);
    });

    testWidgets(
        'HistoryDetailScreen melewati step opsional jika item sehat tanpa SOP/aksi',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const healthyItem = HistoryItem(
        id: 'h-sehat',
        name: 'Baglog Sehat Produktif',
        badge: 'Sehat',
        tone: 'success',
        when: 'Hari ini, 09:00',
        rack: '1-1-A-1',
        col: 1,
        category: HistorySectionCategory.recovered,
      );

      final storage = MemoryTourStorage();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourStorageProvider.overrideWithValue(storage),
            tourAutoTriggerEnabledProvider.overrideWithValue(true),
            currentUserProvider.overrideWith((ref) => _petaniUser),
            historyLocalDataSourceProvider.overrideWithValue(
              _EmptyHistoryDataSource(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const HistoryDetailScreen(
              itemId: 'h-sehat',
              fallbackItem: healthyItem,
            ),
          ),
        ),
      );
      await _pumpPastTourDelay(tester);

      expect(find.text('Dokumentasi Foto Baglog'), findsOneWidget);
      expect(find.text('Langkah 1 dari 2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'ManageFarmersScreen memicu tour 3 langkah saat daftar petani terisi & lewati jika kosong',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final emptyApi = ApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient(
          (req) async => http.Response(
            jsonEncode({'data': []}),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      )..setToken('fake-token');

      final storage = MemoryTourStorage();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourStorageProvider.overrideWithValue(storage),
            tourAutoTriggerEnabledProvider.overrideWithValue(true),
            currentUserProvider.overrideWith((ref) => _pengelolaUser),
            apiClientProvider.overrideWithValue(emptyApi),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ManageFarmersScreen(),
          ),
        ),
      );
      await _pumpPastTourDelay(tester);

      // Kosong -> 2 step kartu otomatis dilewati, hanya FAB yang tampil
      expect(find.text('Tambah / Tautkan Petani Baru'), findsOneWidget);
      expect(find.text('Langkah 1 dari 1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Tambah / Tautkan Petani Baru'), findsNothing);

      // Saat ada petani, semua 3 langkah muncul
      final filledApi = ApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient(
          (req) async => http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 'f-1',
                  'name': 'Petani Satu',
                  'phone': '08123456789',
                  'farmer_id': 'P-01',
                  'is_active': true,
                  'kumbungs': [
                    {'id': 'k-1', 'code': 'A', 'name': 'Kumbung Blok A'},
                  ],
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      )..setToken('fake-token');

      final storage2 = MemoryTourStorage();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourStorageProvider.overrideWithValue(storage2),
            tourAutoTriggerEnabledProvider.overrideWithValue(true),
            currentUserProvider.overrideWith((ref) => _pengelolaUser),
            apiClientProvider.overrideWithValue(filledApi),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ManageFarmersScreen(),
          ),
        ),
      );
      await _pumpPastTourDelay(tester);

      expect(find.text('Daftar Petani & Kumbung Tugas'), findsOneWidget);
      expect(find.text('Langkah 1 dari 3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Edit atau Nonaktifkan Akun'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'ScanScreen memicu tour viewfinder saat kamera selesai inisialisasi',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = MemoryTourStorage();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourStorageProvider.overrideWithValue(storage),
            tourAutoTriggerEnabledProvider.overrideWithValue(true),
            currentUserProvider.overrideWith((ref) => _petaniUser),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ScanScreen(
                onBack: () {},
                onSavedToHistory: () {},
                availableCamerasLoader: () async => const [],
              ),
            ),
          ),
        ),
      );
      await _pumpPastTourDelay(tester);

      expect(find.text('Jaga Jarak 15–30 cm'), findsOneWidget);
      expect(find.text('Langkah 1 dari 4'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
      await tester.pumpAndSettle();
      expect(
        storage.isCompleted(
          userId: _petaniUser.id,
          role: UserRole.petani,
          tourId: TourId.scanViewfinder,
        ),
        isTrue,
      );
    });

    testWidgets(
        'TourContent.buildScanResultSteps bekerja bersama AppBottomSheet & ScanResultSheetContent',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const sampleResult = ScanResult(
        id: 'scan-1',
        diagnosisName: 'Green Mold',
        scientificName: 'Trichoderma sp.',
        confidence: 0.9,
        infectionLocation: 'Cincin Baglog',
        severity: ScanSeverity.treatable,
        steps: [
          ScanStep(
            title: 'Karantina Baglog',
            description: 'Pisahkan dari rak utama.',
          ),
        ],
        rack: 'Rak 1',
        column: 2,
        scannedAt: 'Hari ini, 10:00',
      );

      final diagnosisKey = GlobalKey();
      final mitigationKey = GlobalKey();
      final locationKey = GlobalKey();
      final saveKey = GlobalKey();
      final storage = MemoryTourStorage();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourStorageProvider.overrideWithValue(storage),
            tourAutoTriggerEnabledProvider.overrideWithValue(true),
            currentUserProvider.overrideWith((ref) => _petaniUser),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Stack(
                children: [
                  AppBottomSheet(
                    builder: (ctx, snap, sc) => ScanResultSheetContent(
                      result: sampleResult,
                      scrollController: sc,
                      onSaveToHistory: (_) {},
                      onScanAgain: () {},
                      diagnosisHeaderKey: diagnosisKey,
                      mitigationCardKey: mitigationKey,
                      locationFormKey: locationKey,
                      saveButtonKey: saveKey,
                    ),
                  ),
                  Consumer(
                    builder: (context, ref, _) {
                      return Positioned(
                        top: 20,
                        left: 20,
                        child: TextButton(
                          onPressed: () {
                            ref.read(featureTourControllerProvider).maybeStartTour(
                                  context: context,
                                  tourId: TourId.scanResult,
                                  delay: Duration.zero,
                                  steps: TourContent.buildScanResultSteps(
                                    diagnosisHeaderKey: diagnosisKey,
                                    mitigationKey: mitigationKey,
                                    locationFormKey: locationKey,
                                    saveButtonKey: saveKey,
                                  ),
                                );
                          },
                          child: const Text('Start Result Tour'),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start Result Tour'));
      await tester.pumpAndSettle();

      expect(find.text('Hasil Diagnosis & Keyakinan AI'), findsOneWidget);
      expect(find.text('Langkah 1 dari 4'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Panduan Penanganan (SOP)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Wajib Isi Lokasi Baglog'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Langkah 4 dari 4'), findsOneWidget);
      expect(find.text('Selesai'), findsOneWidget);
      expect(find.text('Simpan ke Riwayat Scan'), findsNWidgets(2));

      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Langkah 4 dari 4'), findsNothing);
      expect(find.text('Simpan ke Riwayat Scan'), findsOneWidget);
    });

    testWidgets('FeatureTourOverlay tidak overflow di layar sempit 360x640',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final targetKey = GlobalKey();
      final storage = MemoryTourStorage();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourStorageProvider.overrideWithValue(storage),
            tourAutoTriggerEnabledProvider.overrideWithValue(true),
            currentUserProvider.overrideWith((ref) => _pengelolaUser),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  key: targetKey,
                  width: 120,
                  height: 60,
                  child: const Text('Target'),
                ),
              ),
            ),
          ),
        ),
      );

      final ctx = tester.element(find.text('Target'));
      final container = ProviderScope.containerOf(ctx);
      container.read(featureTourControllerProvider).maybeStartTour(
            context: ctx,
            tourId: TourId.homeOverview,
            delay: Duration.zero,
            steps: TourContent.buildManualInspectionSteps(
              locationKey: targetKey,
              diagnosisKey: targetKey,
              saveButtonKey: targetKey,
            ),
          );
      await tester.pumpAndSettle();

      expect(find.text('Isi Kode Lokasi Baglog'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Pilih Gejala & Keparahan'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
      await tester.pumpAndSettle();
    });
  });
}
