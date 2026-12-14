import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tiram_sehat/main.dart' as app;

/// End-to-End (E2E) Test Lengkap untuk TiramSehat App.
///
/// Jalankan di perangkat Android / Emulator dengan:
/// `flutter test integration_test/app_e2e_test.dart -d <DEVICE_ID>`
/// atau melalui Android Espresso Instrumentation Test (`connectedAndroidTest`).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const managerPhone = String.fromEnvironment(
    'TEST_MANAGER_PHONE',
    defaultValue: '081100001111',
  );
  const managerPin = String.fromEnvironment(
    'TEST_MANAGER_PIN',
    defaultValue: '123456',
  );

  /// Helper untuk menunggu sampai widget tertentu muncul (berguna untuk API call / transisi).
  Future<bool> waitForFinder(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 250));
      if (finder.evaluate().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  Future<void> enterTextSafely(
    WidgetTester tester,
    Finder finder,
    String text,
  ) async {
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(finder, text);
    await tester.pump(const Duration(milliseconds: 200));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 700));
  }

  Future<void> dismissTourIfVisible(WidgetTester tester) async {
    for (int i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      final skipBtn = find.byKey(const ValueKey('tour_skip_button'));
      if (skipBtn.evaluate().isNotEmpty) {
        await tester.tap(skipBtn.first, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 500));
        return;
      }
    }
  }

  group('TiramSehat E2E User Journey', () {
    testWidgets(
      'E2E Alur Lengkap: Onboarding -> Login (Negatif & Positif) -> Beranda -> Kumbung -> Transaksi (Panen & Penjualan) -> Laporan & PDF -> Riwayat & Inspeksi Manual -> Profil & Logout',
      (WidgetTester tester) async {
        try {
        // 1. Jalankan aplikasi penuh & tunggu StartupSplashOverlay (~3.2 detik) selesai
        await app.main();
        for (int i = 0; i < 14; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }

        // TC-001: Onboarding 3 slide (Pindai -> Solusi -> Panen -> Mulai Sekarang)
        expect(find.text('TiramSehat'), findsOneWidget);
        expect(find.text('Deteksi Cepat Kontaminasi Baglog'), findsOneWidget);
        expect(find.text('Lewati'), findsOneWidget);

        await tester.tap(find.text('Lanjut'));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Panduan Mitigasi Langkah demi Langkah'), findsOneWidget);

        await tester.tap(find.text('Lanjut'));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Catat Panen & Estimasi Pendapatan'), findsOneWidget);

        await tester.tap(find.text('Mulai Sekarang'));
        await tester.pump(const Duration(milliseconds: 800));

        // Pilih role Pengelola dan pastikan masuk ke LoginScreen
        final pengelolaBtn = await waitForFinder(tester, find.text('Pengelola'));
        expect(pengelolaBtn, isTrue, reason: 'Tombol pilih role Pengelola harus tampil');
        await tester.tap(find.text('Pengelola'));
        await tester.pump(const Duration(milliseconds: 400));

        final onLogin = await waitForFinder(
          tester,
          find.text('Selamat Datang, Pengelola!'),
        );
        expect(onLogin, isTrue, reason: 'Harus berpindah ke LoginScreen setelah Onboarding');

        // TC-007: Cek dialog Lupa PIN Masuk?
        await tester.ensureVisible(find.text('Lupa PIN Masuk?'));
        await tester.tap(find.text('Lupa PIN Masuk?'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Bantuan Pemulihan Akun Pengelola'), findsOneWidget);
        await tester.tap(find.text('Mengerti'));
        await tester.pump(const Duration(milliseconds: 400));

        // TC-004: Negative Test — input kosong & PIN < 4 digit
        final loginBtn = find.text('Masuk ke Kumbung');
        await tester.ensureVisible(loginBtn);
        await tester.tap(loginBtn);
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.text('Masukkan Nomor WhatsApp/ID Petani dan PIN.'),
          findsAtLeastNWidgets(1),
        );

        ScaffoldMessenger.of(tester.element(loginBtn)).clearSnackBars();
        await tester.pump(const Duration(milliseconds: 300));

        final textFields = find.byType(TextField);
        expect(textFields, findsAtLeastNWidgets(2));
        await enterTextSafely(tester, textFields.at(0), managerPhone);
        await enterTextSafely(tester, textFields.at(1), '123');
        await tester.ensureVisible(loginBtn);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(loginBtn);
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.text('PIN masuk harus terdiri dari 4–8 angka.'),
          findsAtLeastNWidgets(1),
        );

        // TC-005: Negative Test — Login dengan PIN salah
        ScaffoldMessenger.maybeOf(tester.element(find.byType(Scaffold).first))
            ?.clearSnackBars();
        await tester.pump(const Duration(milliseconds: 300));
        await enterTextSafely(tester, textFields.at(1), '999999');
        await tester.ensureVisible(loginBtn);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(loginBtn);

        final readyAfterWrongPin = await waitForFinder(
          tester,
          loginBtn,
          timeout: const Duration(seconds: 15),
        );
        expect(readyAfterWrongPin, isTrue);
        expect(find.text('Selamat Datang, Pengelola!'), findsOneWidget);

        // TC-003: Positive Test — Login dengan akun Pengelola valid
        ScaffoldMessenger.maybeOf(tester.element(find.byType(Scaffold).first))
            ?.clearSnackBars();
        await tester.pump(const Duration(milliseconds: 300));
        await enterTextSafely(tester, textFields.at(1), managerPin);
        await tester.ensureVisible(loginBtn);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(loginBtn);

        final enteredHome = await waitForFinder(
          tester,
          find.text('Beranda'),
          timeout: const Duration(seconds: 20),
        );
        expect(enteredHome, isTrue, reason: 'Login dengan akun valid harus masuk ke Beranda');

        await dismissTourIfVisible(tester);

        // Verifikasi 5 tab BottomNav & kartu utama Beranda
        expect(find.text('Transaksi'), findsOneWidget);
        expect(find.text('Scan'), findsOneWidget);
        expect(find.text('Laporan'), findsOneWidget);
        expect(find.text('Riwayat'), findsOneWidget);
        expect(find.text('Estimasi Pendapatan Panen'), findsOneWidget);
        expect(find.text('Ringkasan Siklus Baglog'), findsOneWidget);
        expect(find.text('Pengecekan Mandiri Hari Ini'), findsOneWidget);

        // Cek sheet Atur Total Baglog Kumbung (pastikan tour sudah ditutup bila muncul terlambat)
        await dismissTourIfVisible(tester);
        final aturBtn = find.byKey(const Key('edit_kumbung_total_button'));
        await tester.ensureVisible(aturBtn);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(aturBtn);
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Atur Total Baglog Kumbung'), findsOneWidget);
        await tester.tapAt(const Offset(200, 80));
        await tester.pump(const Duration(milliseconds: 400));

        // Cek sheet Kelola dan Pilih Kumbung
        final kumbungIcon = find.byIcon(Icons.home_work_rounded);
        if (kumbungIcon.evaluate().isNotEmpty) {
          await tester.tap(kumbungIcon.first);
          final kumbungSheetShown = await waitForFinder(
            tester,
            find.text('Kelola dan Pilih Kumbung'),
            timeout: const Duration(seconds: 10),
          );
          expect(kumbungSheetShown, isTrue);
          await tester.tapAt(const Offset(200, 80));
          await tester.pump(const Duration(milliseconds: 500));
        }

        // Transaksi: Tab Catat Panen -> Penjualan -> Riwayat & Kas
        await tester.tap(find.text('Transaksi'));
        await tester.pump(const Duration(milliseconds: 600));
        await dismissTourIfVisible(tester);

        expect(find.text('Catat Panen'), findsOneWidget);
        expect(find.text('Berat Jamur Segar Dipanen'), findsOneWidget);
        expect(find.text('Penjualan'), findsOneWidget);
        expect(find.text('Riwayat & Kas'), findsOneWidget);

        final weightField = find.byKey(const ValueKey('harvest-weight-input'));
        await enterTextSafely(tester, weightField, '10');

        final saveHarvestBtn = find.byKey(const Key('save-harvest-button'));
        await tester.ensureVisible(saveHarvestBtn);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(saveHarvestBtn);
        // Otomatis pindah ke subtab Penjualan setelah API Catat Panen selesai
        final onSaleTab = await waitForFinder(
          tester,
          find.text('STOK PANEN TERSEDIA'),
          timeout: const Duration(seconds: 15),
        );
        expect(onSaleTab, isTrue);
        ScaffoldMessenger.maybeOf(tester.element(find.text('STOK PANEN TERSEDIA')))?.clearSnackBars();
        await tester.pump(const Duration(milliseconds: 300));

        final saleWeightField = find.byKey(const Key('sale-weight-input'));
        await enterTextSafely(tester, saleWeightField, '99999');
        expect(find.textContaining('Melebihi sisa stok panen'), findsOneWidget);

        await enterTextSafely(tester, saleWeightField, '5');

        final quickPriceChip = find.text('15k');
        await tester.ensureVisible(quickPriceChip);
        await tester.tap(quickPriceChip);
        await tester.pump(const Duration(milliseconds: 250));

        final saveSaleBtn = find.byKey(const Key('save-sale-button'));
        await tester.ensureVisible(saveSaleBtn);
        await tester.tap(saveSaleBtn);
        await tester.pump(const Duration(seconds: 2));
        ScaffoldMessenger.maybeOf(tester.element(find.text('Riwayat & Kas')))?.clearSnackBars();
        await tester.pump(const Duration(milliseconds: 300));

        // Buka subtab Riwayat & Kas
        final riwayatKasTab = find.text('Riwayat & Kas');
        await tester.ensureVisible(riwayatKasTab);
        await tester.tap(riwayatKasTab);
        await tester.pump(const Duration(milliseconds: 600));
        await dismissTourIfVisible(tester);

        expect(find.text('TOTAL PANEN'), findsOneWidget);
        expect(find.text('TOTAL PENJUALAN'), findsOneWidget);
        expect(find.text('Catatan Riwayat Petik & Kas'), findsOneWidget);

        // Evaluasi & Laporan
        await tester.tap(find.text('Laporan'));
        await tester.pump(const Duration(milliseconds: 600));
        await dismissTourIfVisible(tester);

        expect(find.text('Evaluasi & Laporan'), findsOneWidget);
        await tester.tap(find.text('Bulan Ini'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Tahun Ini'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Minggu Ini'));
        await tester.pump(const Duration(milliseconds: 400));

        final exportPdfBtn = find.text('Unduh Rekap Laporan Resmi (PDF)');
        await tester.ensureVisible(exportPdfBtn);
        await tester.tap(exportPdfBtn);
        await tester.pump(const Duration(milliseconds: 600));

        if (find.text('Ekspor Laporan Resmi (PDF)').evaluate().isNotEmpty) {
          await tester.tap(find.text('Batal'));
          await tester.pump(const Duration(milliseconds: 400));
        }

        // Riwayat Deteksi Baglog & Inspeksi Manual
        await tester.tap(find.text('Riwayat'));
        await tester.pump(const Duration(milliseconds: 600));
        await dismissTourIfVisible(tester);
        expect(find.text('Riwayat Deteksi Baglog'), findsOneWidget);

        final manualCard = find.text('Inspeksi Manual Baglog');
        await tester.ensureVisible(manualCard);
        await tester.tap(manualCard);
        await tester.pump(const Duration(milliseconds: 600));
        await dismissTourIfVisible(tester);

        expect(find.text('Green Mold'), findsOneWidget);
        expect(find.text('Black Mold'), findsOneWidget);

        final saveManualBtn = find.text('Simpan Inspeksi Manual');
        await tester.ensureVisible(saveManualBtn);
        await tester.tap(saveManualBtn);
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          find.text('Rak (angka), baris (huruf A-Z), dan kolom (angka) wajib diisi.'),
          findsOneWidget,
        );

        await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
        await tester.pump(const Duration(milliseconds: 500));

        // Profil & Logout
        final profileIcon = find.byIcon(Icons.person_rounded);
        expect(profileIcon, findsOneWidget);
        await tester.tap(profileIcon);
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Ganti Password / PIN'), findsOneWidget);
        expect(find.text('Keluar (Logout)'), findsOneWidget);
        await tester.tap(find.text('Keluar (Logout)'));
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Keluar dari Akun?'), findsOneWidget);
        await tester.tap(find.text('Keluar'));

        final backToLogin = await waitForFinder(
          tester,
          find.textContaining('Selamat Datang,'),
          timeout: const Duration(seconds: 10),
        );
        expect(backToLogin, isTrue, reason: 'Setelah logout harus kembali ke LoginScreen');
        } finally {
          app.disposeAppSemanticsHandle();
        }
      },
    );
  });
}
