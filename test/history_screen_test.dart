import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tiram_sehat/features/history/data/datasources/history_local_datasource.dart';
import 'package:tiram_sehat/features/history/domain/models/history_item.dart';
import 'package:tiram_sehat/features/history/history_detail_screen.dart';
import 'package:tiram_sehat/features/history/history_screen.dart';
import 'package:tiram_sehat/features/history/manual_inspection_screen.dart';
import 'package:tiram_sehat/features/history/presentation/providers/history_provider.dart';

const _historySeed = <HistoryItem>[
  HistoryItem(
    id: 'h-green',
    name: 'Green Mold (Trichoderma sp.)',
    badge: 'Bisa Diobati',
    tone: 'warning',
    when: 'Hari ini, 08:00',
    rack: '1-1-1-1',
    col: 1,
    category: HistorySectionCategory.actionRequired,
    status: 'Status: Menunggu Desinfeksi',
    tag: 'Scan Kamera',
    actionLabel: 'Konfirmasi Selesai Diobati',
    infectionLocation: 'Cincin & Leher Baglog',
  ),
  HistoryItem(
    id: 'h-black',
    name: 'Black Bread Mold (Rhizopus)',
    badge: 'Harus Dibuang',
    tone: 'danger',
    when: 'Hari ini, 07:00',
    rack: '1-1-1-2',
    col: 2,
    category: HistorySectionCategory.actionRequired,
    status: 'Status: Menunggu Pemusnahan',
    tag: 'Scan Kamera',
    actionLabel: 'Konfirmasi Buang Baglog',
  ),
  HistoryItem(
    id: 'h-other',
    name: 'Black Mold (Aspergillus niger)',
    badge: 'Harus Dibuang',
    tone: 'danger',
    when: 'Hari ini, 06:00',
    rack: '1-1-1-3',
    col: 3,
    category: HistorySectionCategory.actionRequired,
    status: 'Status: Menunggu Pemusnahan',
    tag: 'Scan Kamera',
    actionLabel: 'Konfirmasi Buang Baglog',
  ),
];

class _FakeHistoryDataSource extends HistoryLocalDataSource {
  @override
  List<HistoryItem> getItems() => List.of(_historySeed);
}

Widget _buildHistoryApp() {
  return ProviderScope(
    overrides: [
      historyLocalDataSourceProvider.overrideWithValue(
        _FakeHistoryDataSource(),
      ),
    ],
    child: const MaterialApp(
      home: Scaffold(
        body: HistoryScreen(),
      ),
    ),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('HistoryScreen renders title, search, filter chips, and cards without inline dropdown',
      (WidgetTester tester) async {
    await tester.pumpWidget(_buildHistoryApp());
    await tester.pump();

    // Pastikan judul dan subtitle tampil
    expect(find.text('Riwayat Deteksi Baglog'), findsOneWidget);
    expect(
      find.text('Riwayat inspeksi kamera & diagnosis on-device'),
      findsOneWidget,
    );

    // Pastikan filter chip tampil
    expect(find.textContaining('Semua Temuan'), findsOneWidget);
    expect(find.textContaining('Perlu Tindakan'), findsOneWidget);
    expect(find.text('Harus Dibuang (2)'), findsOneWidget);

    // Pastikan kartu pertama tampil
    expect(find.text('Green Mold (Trichoderma sp.)'), findsOneWidget);

    // Pastikan tombol aksi dropdown tidak lagi tampil inline di halaman daftar
    expect(find.text('Konfirmasi Buang Baglog'), findsNothing);
    expect(find.text('Konfirmasi Selesai Diobati'), findsNothing);
  });

  testWidgets('Tapping a history card navigates to HistoryDetailScreen and updates status',
      (WidgetTester tester) async {
    await tester.pumpWidget(_buildHistoryApp());
    await tester.pump();

    // Ketuk kartu Black Bread Mold (Rhizopus) untuk pindah ke halaman detail
    await tester.tap(find.text('Black Bread Mold (Rhizopus)'));
    await tester.pumpAndSettle();

    expect(find.byType(HistoryDetailScreen), findsOneWidget);
    expect(find.text('Detail Riwayat Baglog'), findsOneWidget);
    expect(find.text('Konfirmasi Buang Baglog'), findsOneWidget);

    // Tekan tombol konfirmasi di halaman detail
    await tester.ensureVisible(find.text('Konfirmasi Buang Baglog'));
    await tester.tap(find.text('Konfirmasi Buang Baglog'));
    await tester.pumpAndSettle();

    expect(find.text('Status: Baglog telah dimusnahkan'), findsOneWidget);
  });

  testWidgets('Tapping Inspeksi Manual Baglog opens ManualInspectionScreen and saves entry',
      (WidgetTester tester) async {
    await tester.pumpWidget(_buildHistoryApp());
    await tester.pump();

    // Scroll ke kartu Inspeksi Manual Baglog di bawah
    final manualCard = find.text('Inspeksi Manual Baglog');
    await tester.ensureVisible(manualCard);
    await tester.tap(manualCard);
    await tester.pumpAndSettle();

    expect(find.byType(ManualInspectionScreen), findsOneWidget);
    expect(find.text('Lokasi Baglog'), findsOneWidget);

    // Isi lokasi: <rak>-<baris huruf>-<kolom> (kumbung otomatis dari header)
    final locationFields = find.byType(TextField);
    await tester.enterText(locationFields.at(0), '2');
    await tester.enterText(locationFields.at(1), 'A');
    await tester.enterText(locationFields.at(2), '4');
    await tester.pump();

    // Pilih kondisi Black Mold (preset aktif: Green Mold & Black Mold)
    await tester.tap(find.text('Black Mold'));
    await tester.pump();

    // Scroll ke tombol simpan dan simpan
    final saveBtn = find.text('Simpan Inspeksi Manual');
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    // Kembali ke HistoryScreen dan pastikan item baru muncul
    expect(find.byType(HistoryScreen), findsOneWidget);
    expect(find.text('Black Mold (Rhizopus sp.)'), findsOneWidget);
  });

  testWidgets('Detail riwayat hasil scan kamera menyembunyikan Area / Lokasi Gejala pada Baglog',
      (WidgetTester tester) async {
    await tester.pumpWidget(_buildHistoryApp());
    await tester.pump();

    await tester.tap(find.text('Green Mold (Trichoderma sp.)'));
    await tester.pumpAndSettle();

    expect(find.byType(HistoryDetailScreen), findsOneWidget);
    expect(find.text('Area / Lokasi Gejala pada Baglog'), findsNothing);
  });
}
