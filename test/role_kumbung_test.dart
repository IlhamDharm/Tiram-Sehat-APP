import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tiram_sehat/core/auth/auth_session.dart';
import 'package:tiram_sehat/core/components/bottom_nav.dart';
import 'package:tiram_sehat/core/network/api_providers.dart';
import 'package:tiram_sehat/features/harvest/harvest_screen.dart';
import 'package:tiram_sehat/features/home/data/models/home_summary.dart';
import 'package:tiram_sehat/features/home/home_screen.dart';
import 'package:tiram_sehat/features/profile/manage_farmers_screen.dart';
import 'package:tiram_sehat/features/report/report_screen.dart';
import 'package:tiram_sehat/features/shell/app_shell.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  test('UserRole.fromApi memetakan officer/pengelola dan farmer/petani', () {
    expect(UserRole.fromApi('officer'), UserRole.pengelola);
    expect(UserRole.fromApi('pengelola'), UserRole.pengelola);
    expect(UserRole.fromApi('admin'), UserRole.pengelola);
    expect(UserRole.fromApi('farmer'), UserRole.petani);
    expect(UserRole.fromApi('petani'), UserRole.petani);
  });

  testWidgets('BottomNav menampilkan semua tab untuk lihat saja & scan/riwayat',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BottomNav(
            active: BottomNavTab.home,
            onChange: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('Beranda'), findsOneWidget);
    expect(find.text('Transaksi'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Laporan'), findsOneWidget);
    expect(find.text('Riwayat'), findsOneWidget);
  });

  testWidgets('Petani hanya mode lihat saja di Buku Panen & Laporan',
      (WidgetTester tester) async {
    const petaniUser = AuthUser(
      id: 'f1',
      name: 'Budi Petani',
      role: UserRole.petani,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => petaniUser),
        ],
        child: const MaterialApp(home: Scaffold(body: HarvestScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Riwayat Transaksi & Kas'), findsOneWidget);
    expect(find.text('Simpan Hasil Panen'), findsNothing);
    expect(
      find.textContaining('Anda masuk sebagai Petani (Mode Lihat Saja)'),
      findsOneWidget,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => petaniUser),
        ],
        child: const MaterialApp(home: Scaffold(body: ReportScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unduh Rekap Laporan Resmi (PDF)'), findsNothing);
    expect(
      find.textContaining('Mode Lihat Saja'),
      findsOneWidget,
    );
  });

  testWidgets('Menu Profil Petani tidak menampilkan Kelola Akun Petani',
      (WidgetTester tester) async {
    const petaniUser = AuthUser(
      id: 'f1',
      name: 'Budi Petani',
      role: UserRole.petani,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => petaniUser),
        ],
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.person_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Ganti Password / PIN'), findsOneWidget);
    expect(find.text('Keluar (Logout)'), findsOneWidget);
    expect(find.text('Kelola Akun Petani'), findsNothing);
  });

  test('HomeSummary.fromJson membaca total pendapatan semua kumbung', () {
    final summary = HomeSummary.fromJson({
      'date': '2026-12-07',
      'today_kg': 12.5,
      'today_income': 187500,
      'delta_pct': 10.0,
      'total_kumbung_baglogs': 1000,
      'active_baglogs': 950,
      'healthy_baglogs': 950,
      'contaminated_baglogs': 50,
      'baglog_breakdown': {'sehat': 950},
      'self_check': {'checked': 20, 'target': 100},
      'recent_harvests': [],
      'all_kumbungs_total_income': 1250000,
      'all_kumbungs_total_kg': 85.0,
      'all_kumbungs_today_income': 187500,
      'kumbung_incomes': [
        {
          'kumbung_id': 'k1',
          'kumbung_code': 'A',
          'kumbung_name': 'Kumbung A',
          'total_kg': 50.0,
          'total_income': 750000,
          'today_income': 187500,
        },
        {
          'kumbung_id': 'k2',
          'kumbung_code': 'B',
          'kumbung_name': 'Kumbung B',
          'total_kg': 35.0,
          'total_income': 500000,
          'today_income': 0,
        },
      ],
    });

    expect(summary.allKumbungsTotalIncome, 1250000);
    expect(summary.allKumbungsTotalKg, 85.0);
    expect(summary.kumbungIncomes.length, 2);
    expect(summary.kumbungIncomes[1].kumbungName, 'Kumbung B');
  });

  test('ManagedFarmerItem.fromJson memetakan banyak kumbung yang ditugaskan', () {
    final item = ManagedFarmerItem.fromJson({
      'id': 'f-1',
      'name': 'Amin',
      'phone': '081234567890',
      'is_active': true,
      'kumbungs': [
        {'id': 'k1', 'code': 'A', 'name': 'Kumbung Blok A'},
        {'id': 'k2', 'code': 'B', 'name': 'Kumbung Blok B'},
      ],
    });

    expect(item.name, 'Amin');
    expect(item.isActive, isTrue);
    expect(item.kumbungs.length, 2);
    expect(item.kumbungs[1].name, 'Kumbung Blok B');
  });

  testWidgets('Petani switcher sheet menjelaskan batas kumbung yang ditugaskan',
      (WidgetTester tester) async {
    const petaniUser = AuthUser(
      id: 'f1',
      name: 'Amin',
      role: UserRole.petani,
      kumbungs: [
        KumbungInfo(id: 'k1', code: 'A', name: 'Kumbung Blok A'),
      ],
      activeKumbungId: 'k1',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => petaniUser),
        ],
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.home_work_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Pindah Kumbung (Petani)'), findsOneWidget);
    expect(
      find.text('Anda hanya dapat berpindah ke kumbung yang ditugaskan oleh Pengelola.'),
      findsOneWidget,
    );
  });

  testWidgets('Pengelola mendapat notifikasi jika kode kumbung sudah digunakan',
      (WidgetTester tester) async {
    const pengelolaUser = AuthUser(
      id: 'm1',
      name: 'Pak Pengelola',
      role: UserRole.pengelola,
      kumbungs: [
        KumbungInfo(id: 'k1', code: 'A', name: 'Kumbung Blok A'),
      ],
      activeKumbungId: 'k1',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => pengelolaUser),
        ],
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.home_work_rounded));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tambah Kumbung Baru'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Nama Kumbung'),
      'Kumbung Baru',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Kode Kumbung'),
      'a',
    );
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();

    expect(
      find.text('Kode kumbung "A" sudah digunakan. Gunakan kode lain.'),
      findsAtLeastNWidgets(1),
    );
  });

  testWidgets(
      'HomeScreen menampilkan Selamat Datang sesuai nama user dan default Kumbung...',
      (WidgetTester tester) async {
    const pengelolaNoKumbung = AuthUser(
      id: 'm1',
      name: 'Pengelola Utama',
      role: UserRole.pengelola,
      kumbungs: [],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => pengelolaNoKumbung),
        ],
        child: const MaterialApp(home: Scaffold(body: HomeScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Selamat Datang, Pengelola Utama'), findsOneWidget);
    expect(find.text('Kumbung...'), findsOneWidget);
  });

  testWidgets('Pengelola melihat tombol edit dan hapus di sebelah kanan kumbung',
      (WidgetTester tester) async {
    const pengelolaUser = AuthUser(
      id: 'm1',
      name: 'Pak Pengelola',
      role: UserRole.pengelola,
      kumbungs: [
        KumbungInfo(id: 'k1', code: 'A', name: 'Kumbung Blok A'),
      ],
      activeKumbungId: 'k1',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => pengelolaUser),
        ],
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.home_work_rounded));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Edit Kumbung'), findsOneWidget);
    expect(find.byTooltip('Hapus Kumbung'), findsOneWidget);

    await tester.tap(find.byTooltip('Edit Kumbung'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Kumbung'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Nama Kumbung'),
      'Kumbung Utama',
    );
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();

    expect(find.text('Kumbung Utama'), findsAtLeastNWidgets(1));
  });

  testWidgets('Sheet kumbung tidak overflow dengan 4 kumbung',
      (WidgetTester tester) async {
    const pengelolaUser = AuthUser(
      id: 'm1',
      name: 'Pengelola Utama',
      role: UserRole.pengelola,
      kumbungs: [
        KumbungInfo(id: 'k1', code: 'A', name: 'Kumbung Blok A'),
        KumbungInfo(id: 'k2', code: 'B', name: 'Kumbung Blok B'),
        KumbungInfo(id: 'k3', code: 'U1577', name: 'Kumbung Uji U1577'),
        KumbungInfo(id: 'k4', code: 'U2242', name: 'Kumbung Uji U2242'),
      ],
      activeKumbungId: 'k1',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => pengelolaUser),
        ],
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.home_work_rounded));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Kelola dan Pilih Kumbung'), findsOneWidget);
    expect(find.text('Tambah Kumbung Baru'), findsOneWidget);
    expect(find.text('Kumbung Blok A'), findsAtLeastNWidgets(1));
    expect(find.text('Kumbung Uji U2242'), findsOneWidget);
  });

  testWidgets(
      'Sheet kumbung bisa di-scroll jika lebih dari 4 kumbung tanpa overflow',
      (WidgetTester tester) async {
    final manyKumbungs = List.generate(
      7,
      (i) => KumbungInfo(
        id: 'k${i + 1}',
        code: 'K${i + 1}',
        name: 'Kumbung Blok ${String.fromCharCode(65 + i)}',
      ),
    );

    final pengelolaUser = AuthUser(
      id: 'm1',
      name: 'Pengelola Utama',
      role: UserRole.pengelola,
      kumbungs: manyKumbungs,
      activeKumbungId: 'k1',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => pengelolaUser),
        ],
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.home_work_rounded));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Kelola dan Pilih Kumbung'), findsOneWidget);
    expect(find.text('Tambah Kumbung Baru'), findsOneWidget);
    expect(find.byType(ListView), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Kumbung Blok G'),
      120,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kumbung Blok G'), findsOneWidget);
    // Header and bottom action remain pinned outside the scrolling list.
    expect(find.text('Kelola dan Pilih Kumbung'), findsOneWidget);
    expect(find.text('Tambah Kumbung Baru'), findsOneWidget);
  });
}
