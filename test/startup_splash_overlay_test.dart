import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tiram_sehat/features/auth/startup_splash_overlay.dart';

void main() {
  testWidgets('StartupSplashOverlay completes and reveals child', (
    WidgetTester tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: StartupSplashOverlay(
          duration: const Duration(milliseconds: 500),
          child: Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => tapped = true,
                child: const Text('Lanjut'),
              ),
            ),
          ),
        ),
      ),
    );

    // Awal animasi: overlay masih ada
    expect(find.byType(ClipPath), findsOneWidget);

    // Setelah animasi selesai: overlay dilepas dan child bisa diketuk
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(find.byType(ClipPath), findsNothing);

    await tester.tap(find.text('Lanjut'));
    expect(tapped, isTrue);
  });
}
