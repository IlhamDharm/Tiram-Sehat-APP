import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tiram_sehat/main.dart' as app;

/// End-to-End (E2E) Test Lengkap untuk TiramSehat App.
///
/// Jalankan di perangkat Android / Emulator dengan:
/// `flutter test integration_test/app_e2e_test.dart`
/// atau melalui Android Espresso Instrumentation Test (`connectedAndroidTest`).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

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

  Future<void> dismissTourIfVisible(WidgetTester tester) async {
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      final skipBtn = find.byKey(const ValueKey('tour_skip_button'));
      if (skipBtn.evaluate().isNotEmpty) {
        await tester.ensureVisible(skipBtn.first);
        await tester.tap(skipBtn.first);
        await tester.pump(const Duration(milliseconds: 600));
        return;
      }
    }
  }

  group('TiramSehat E2E User Journey', () {
    testWidgets(
      'TC-01 s/d TC-06: Onboarding -> Login (Negative & Positive) -> Beranda -> Transaksi -> Laporan -> Riwayat -> Logout',
      (WidgetTester tester) async {
        try {
        // 1. Jalankan aplikasi penuh
        await app.main();
        await tester.pump(const Duration(milliseconds: 1200));

        // TC-01a: Onboarding tampil
        expect(find.text('TiramSehat'), findsOneWidget);
        expect(find.text('Lewati'), findsOneWidget);

        await tester.tap(find.text('Lewati'));
        await tester.pump(const Duration(milliseconds: 800));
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
        expect(onLogin, isTrue, reason: 'Harus berpindah ke LoginScreen setelah Lewati');

        // TC-01b: Negative Test — Login dengan PIN salah
        final textFields = find.byType(TextField);
        expect(textFields, findsAtLeastNWidgets(2));

        await tester.enterText(textFields.at(0), '081100001111');
        await tester.enterText(textFields.at(1), '999999');
        await tester.pump(const Duration(milliseconds: 300));

        final loginBtn = find.text('Masuk ke Kumbung');
        await tester.ensureVisible(loginBtn);
        await tester.tap(loginBtn);

        // Tunggu respons error dari server
        await tester.pump(const Duration(seconds: 3));
        // Masih di LoginScreen (tidak masuk ke Beranda)
        expect(find.text('Selamat Datang, Pengelola!'), findsOneWidget);

        // TC-01c: Positive Test — Login dengan akun Pengelola awal (081100001111 / 123456)
        await tester.enterText(textFields.at(1), '123456');
        await tester.pump(const Duration(milliseconds: 300));

        await tester.ensureVisible(loginBtn);
        await tester.tap(loginBtn);

        // Tunggu sampai masuk AppShell (BottomNav 'Beranda' muncul)
        final enteredHome = await waitForFinder(
          tester,
          find.text('Beranda'),
          timeout: const Duration(seconds: 20),
        );
        expect(enteredHome, isTrue, reason: 'Login dengan akun valid harus masuk ke Beranda');

        // Tutup Feature Tour spotlight jika otomatis muncul untuk user baru
        await dismissTourIfVisible(tester);

        // TC-02: Verifikasi Dashboard Beranda
        expect(find.text('Transaksi'), findsOneWidget);
        expect(find.text('Laporan'), findsOneWidget);
        expect(find.text('Riwayat'), findsOneWidget);

        // TC-03: Transaksi (Catat Panen -> Penjualan -> Riwayat & Kas)
        await tester.tap(find.text('Transaksi'));
        await tester.pump(const Duration(milliseconds: 600));
        await dismissTourIfVisible(tester);

        expect(find.text('Catat Panen'), findsOneWidget);
        expect(find.text('Penjualan'), findsOneWidget);
        expect(find.text('Riwayat & Kas'), findsOneWidget);

        final weightField = find.byKey(const ValueKey('harvest-weight-input'));
        await tester.ensureVisible(weightField);
        await tester.enterText(weightField, '12.5');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 500));

        final saveHarvestBtn = find.byKey(const Key('save-harvest-button'));
        await tester.ensureVisible(saveHarvestBtn);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(saveHarvestBtn);
        await tester.pump(const Duration(seconds: 2));
        await dismissTourIfVisible(tester);

        // Otomatis pindah ke tab Penjualan -> catat penjualan 10 Kg
        final saleWeightField = find.byKey(const Key('sale-weight-input'));
        if (saleWeightField.evaluate().isNotEmpty) {
          await tester.ensureVisible(saleWeightField);
          await tester.enterText(saleWeightField, '10');
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pump(const Duration(milliseconds: 400));

          final saveSaleBtn = find.byKey(const Key('save-sale-button'));
          await tester.ensureVisible(saveSaleBtn);
          await tester.tap(saveSaleBtn);
          await tester.pump(const Duration(seconds: 2));
        }

        // Scroll kembali ke atas agar tab Riwayat & Kas terlihat sebelum diketuk
        final riwayatTab = find.text('Riwayat & Kas');
        await tester.ensureVisible(riwayatTab);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(riwayatTab);
        await tester.pump(const Duration(milliseconds: 800));
        expect(find.text('Catatan Riwayat Petik & Kas'), findsOneWidget);
        await dismissTourIfVisible(tester);

        // TC-05: Evaluasi & Laporan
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

        // Tutup modal bottom sheet PDF jika terbuka
        if (find.text('Ekspor Laporan Resmi (PDF)').evaluate().isNotEmpty) {
          await tester.tapAt(const Offset(200, 100));
          await tester.pump(const Duration(milliseconds: 500));
        }

        // TC-04 (Riwayat Deteksi Baglog)
        await tester.tap(find.text('Riwayat'));
        await tester.pump(const Duration(milliseconds: 600));
        await dismissTourIfVisible(tester);
        expect(find.text('Riwayat Deteksi Baglog'), findsOneWidget);

        // TC-06: Logout lewat Menu Profil
        final profileIcon = find.byIcon(Icons.person_rounded);
        expect(profileIcon, findsOneWidget);
        await tester.tap(profileIcon);
        await tester.pump(const Duration(milliseconds: 500));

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
