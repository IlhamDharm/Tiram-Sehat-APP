import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tiram_sehat/core/auth/auth_session.dart';
import 'package:tiram_sehat/core/components/farmer_cap_icon.dart';

void main() {
  testWidgets(
      'FarmerCapIcon menjaga ukuran presisi di parent longgar maupun ketat',
      (WidgetTester tester) async {
    const looseKey = Key('loose_cap');
    const tightKey = Key('tight_cap');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const Row(
                children: [
                  FarmerCapIcon(key: looseKey, size: 18),
                ],
              ),
              Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(shape: BoxShape.circle),
                child: const FarmerCapIcon(key: tightKey, size: 26),
              ),
            ],
          ),
        ),
      ),
    );

    final loosePaintSize = tester.getSize(
      find.descendant(
        of: find.byKey(looseKey),
        matching: find.byType(CustomPaint),
      ),
    );
    final tightPaintSize = tester.getSize(
      find.descendant(
        of: find.byKey(tightKey),
        matching: find.byType(CustomPaint),
      ),
    );

    expect(loosePaintSize, const Size(18, 18));
    expect(tightPaintSize, const Size(26, 26));
  });

  testWidgets('RoleIcon memetakan ikon Pengelola dan Petani dengan benar',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              RoleIcon(role: UserRole.pengelola, size: 20),
              RoleIcon(role: UserRole.petani, size: 20),
            ],
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.admin_panel_settings_rounded), findsOneWidget);
    expect(find.byType(FarmerCapIcon), findsOneWidget);
    expect(find.byIcon(Icons.agriculture_rounded), findsNothing);
  });
}
