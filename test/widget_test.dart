import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tiram_sehat/core/theme/app_theme.dart';
import 'package:tiram_sehat/features/harvest/harvest_screen.dart';
import 'package:tiram_sehat/features/shell/app_shell.dart';
import 'package:tiram_sehat/main.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: TiramSehatApp()));
    // Layar pembuka kini onboarding yang punya animasi berulang, jadi tidak
    // bisa memakai `pumpAndSettle` (tidak akan pernah "settle").
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('TiramSehat'), findsOneWidget);
  });

  testWidgets('Buku Panen menampilkan salinan §8.2 dan estimasi realtime',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: HarvestScreen()),
        ),
      ),
    );

    expect(find.text('Catat Hasil Panen'), findsOneWidget);
    expect(find.text('0,0 Kg × Rp 15.000'), findsOneWidget);
    expect(find.text('Rp 0'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('harvest-weight-input')),
      '19',
    );
    await tester.pump();

    expect(find.text('19,0 Kg × Rp 15.000'), findsOneWidget);
    expect(find.text('Rp 285.000'), findsOneWidget);
  });

  testWidgets('App shell membuka tab Buku Panen dan menampilkan menu profil',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: AppShell()),
      ),
    );

    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(find.byIcon(Icons.logout_rounded), findsNothing);

    await tester.tap(find.byIcon(Icons.menu_book_rounded));
    await tester.pump();

    expect(find.text('Catat Hasil Panen'), findsOneWidget);

    // Ketuk tombol profil membuka menu Ganti PIN, Kelola Akun Petani & Logout
    await tester.tap(find.byIcon(Icons.person_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Ganti Password / PIN'), findsOneWidget);
    expect(find.text('Kelola Akun Petani'), findsOneWidget);
    expect(find.text('Keluar (Logout)'), findsOneWidget);

    await tester.tap(find.text('Keluar (Logout)'));
    await tester.pumpAndSettle();
    expect(find.text('Keluar dari Akun?'), findsOneWidget);
  });
}
