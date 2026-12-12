import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:tiram_sehat/core/network/api_client.dart';
import 'package:tiram_sehat/core/services/scan_api_service.dart';
import 'package:tiram_sehat/features/history/data/datasources/history_local_datasource.dart';
import 'package:tiram_sehat/features/history/domain/models/history_item.dart';
import 'package:tiram_sehat/features/history/history_detail_screen.dart';
import 'package:tiram_sehat/features/history/history_screen.dart';
import 'package:tiram_sehat/features/history/presentation/providers/history_provider.dart';
import 'package:tiram_sehat/features/scan/data/services/on_device_classifier_service.dart';
import 'package:tiram_sehat/features/scan/domain/models/scan_result.dart';
import 'package:tiram_sehat/features/scan/widgets/scan_result_sheet.dart';

Uint8List _encodeTestImage({
  required int width,
  required int height,
  required int r,
  required int g,
  required int b,
  int? exifOrientation,
}) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(x, y, r, g, b);
    }
  }
  if (exifOrientation != null) {
    image.exif.imageIfd.orientation = exifOrientation;
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 100));
}

void main() {
  group('Preprocess Unified Model [1, 416, 416, 3]', () {
    test('melakukan center square crop, resize 416x416 RGB, dan menjaga rentang 0..255', () {
      // Buat gambar non-persegi (800x400): sisi kiri & kanan hitam (0,0,0),
      // area tengah 400x400 berwarna (200, 120, 40).
      final src = img.Image(width: 800, height: 400);
      for (var y = 0; y < 400; y++) {
        for (var x = 0; x < 800; x++) {
          if (x >= 200 && x < 600) {
            src.setPixelRgb(x, y, 200, 120, 40);
          } else {
            src.setPixelRgb(x, y, 0, 0, 0);
          }
        }
      }
      final pngBytes = Uint8List.fromList(img.encodePng(src));

      final tensor = preprocessImageForUnifiedModel(pngBytes);
      expect(tensor.length, 416 * 416 * 3);

      // Piksel pojok kiri atas hasil center crop harus berasal dari area tengah (bukan hitam).
      expect(tensor[0], closeTo(200.0, 1.0));
      expect(tensor[1], closeTo(120.0, 1.0));
      expect(tensor[2], closeTo(40.0, 1.0));
    });

    test('menerapkan bakeOrientation sebelum crop dan menjaga nilai > 1.0', () {
      final bytes = _encodeTestImage(
        width: 320,
        height: 480,
        r: 220,
        g: 150,
        b: 80,
        exifOrientation: 6,
      );

      final tensor = preprocessImageForUnifiedModel(bytes);
      expect(tensor.length, 416 * 416 * 3);
      // Rentang [0..255], bukan [0..1]
      expect(tensor[0], greaterThan(150.0));
      expect(tensor[1], greaterThan(100.0));
      expect(tensor[2], greaterThan(40.0));
    });
  });

  group('Lapis 1 Color Guard (isPlausibleBaglogColor)', () {
    test('menolak latar biru/cyan (e-KTP), merah/pink/oranye mencolok, dan kuning jenuh (Rubik)', () {
      final blueEktp = _encodeTestImage(
        width: 416,
        height: 416,
        r: 45,
        g: 155,
        b: 225,
      );
      expect(prepareUnifiedModelInput(blueEktp).colorOk, isFalse);

      final brightRedPink = _encodeTestImage(
        width: 416,
        height: 416,
        r: 215,
        g: 95,
        b: 115,
      );
      expect(prepareUnifiedModelInput(brightRedPink).colorOk, isFalse);

      final rubikYellow = _encodeTestImage(
        width: 416,
        height: 416,
        r: 205,
        g: 195,
        b: 30,
      );
      expect(prepareUnifiedModelInput(rubikYellow).colorOk, isFalse);

      final warmSawdust = _encodeTestImage(
        width: 416,
        height: 416,
        r: 235,
        g: 200,
        b: 145,
      );
      expect(prepareUnifiedModelInput(warmSawdust).colorOk, isTrue);
    });

    test('meloloskan warna natural baglog (putih miselium, hijau trichoderma, gelap black mold)', () {
      final whiteMycelium = _encodeTestImage(
        width: 416,
        height: 416,
        r: 230,
        g: 226,
        b: 218,
      );
      expect(prepareUnifiedModelInput(whiteMycelium).colorOk, isTrue);

      final greenMold = _encodeTestImage(
        width: 416,
        height: 416,
        r: 45,
        g: 135,
        b: 60,
      );
      expect(prepareUnifiedModelInput(greenMold).colorOk, isTrue);

      final blackMold = _encodeTestImage(
        width: 416,
        height: 416,
        r: 30,
        g: 28,
        b: 26,
      );
      expect(prepareUnifiedModelInput(blackMold).colorOk, isTrue);
    });
  });

  group('Lapis 2 & 3 Asymmetric Dual-Gate Validation [1, 4]', () {
    test('menolak kasus e-KTP dan wajah manusia yang sebelumnya lolos sebagai Black Mold', () {
      // Kasus e-KTP: baglogConf 0.05%, Black Mold 80.25%, colorOk false
      final ektpEval = evaluateBaglogDualGate(
        [0.8025, 0.10, 0.0975, 0.0005],
        colorOk: false,
      );
      expect(ektpEval.colorOk, isFalse);
      expect(ektpEval.isBaglog, isFalse);
      expect(ektpEval.isValidDiagnosis, isFalse);
      expect(ektpEval.status, contains('Bukan Baglog'));

      // Kasus wajah manusia (totalMold < 0.85): ditolak sebagai Bukan Baglog
      final faceEval = evaluateBaglogDualGate(
        [0.7269, 0.10, 0.1731, 0.049],
        colorOk: true,
      );
      expect(faceEval.isBaglog, isFalse);
      expect(faceEval.isValidDiagnosis, isFalse);

      // Kasus borderline Black Mold close-up (seperti foto baglog Black Mold 3.3%, Black 73%, Green 25%):
      // tidak ditolak mentah-mentah sebagai bukan baglog, melainkan diarahkan ke Perlu Cek Manual
      final borderlineBlackMold = evaluateBaglogDualGate(
        [0.7297, 0.2510, 0.0193, 0.033],
        colorOk: true,
      );
      expect(borderlineBlackMold.isBaglog, isTrue);
      expect(borderlineBlackMold.isValidDiagnosis, isFalse);
      expect(borderlineBlackMold.status, 'Tidak Yakin / Perlu Cek Manual');

      // Bahkan jika baglogConf tinggi (YOLO 0.50), Color Guard tetap menolak objek berwarna asing
      final alienWithHighYolo = evaluateBaglogDualGate(
        [0.05, 0.05, 0.90, 0.50],
        colorOk: false,
      );
      expect(alienWithHighYolo.isBaglog, isFalse);

      // Kasus kubus Rubik (baglogConf 2.3%, Green Mold 63.3%, margin 0.319):
      // ditolak oleh Color Guard maupun pengetatan close-up Green Mold (>= 0.68, margin >= 0.38)
      final rubikColorRejected = evaluateBaglogDualGate(
        [0.314, 0.633, 0.053, 0.023],
        colorOk: false,
      );
      expect(rubikColorRejected.isBaglog, isFalse);
      final rubikGateRejected = evaluateBaglogDualGate(
        [0.314, 0.633, 0.053, 0.023],
        colorOk: true,
      );
      expect(rubikGateRejected.isBaglog, isFalse);
    });

    test('jalur YOLO meloloskan baglog saat baglogConf >= 0.11 (termasuk Green Mold 12.1%)', () {
      final yoloPass = evaluateBaglogDualGate(
        [0.2456, 0.5359, 0.2185, 0.121],
        colorOk: true,
      );
      expect(yoloPass.isBaglog, isTrue);
      expect(yoloPass.isValidDiagnosis, isTrue);
      expect(yoloPass.label, 'greenmold');
    });

    test('asymmetric close-up gate: meloloskan Green/Healthy (>=0.68, margin>=0.38) & Black Mold (>=0.78, margin>=0.65)', () {
      // Green Mold close-up: baglogConf 0.05 >= 0.02, top1 0.72 >= 0.68, margin 0.56 >= 0.38
      final greenCloseUp = evaluateBaglogDualGate(
        [0.16, 0.72, 0.12, 0.05],
        colorOk: true,
      );
      expect(greenCloseUp.isBaglog, isTrue);
      expect(greenCloseUp.isValidDiagnosis, isTrue);
      expect(greenCloseUp.label, 'greenmold');

      // Green Mold dengan baglogConf < 0.02 ditolak
      final tooLowDetector = evaluateBaglogDualGate(
        [0.05, 0.85, 0.10, 0.01],
        colorOk: true,
      );
      expect(tooLowDetector.isBaglog, isFalse);

      // Black Mold close-up nyata (3.3%, Black 81.4%, Healthy 9.9%, Green 8.8%, margin 0.715):
      // langsung lolos sebagai diagnosa valid Black Mold
      final blackCloseUp = evaluateBaglogDualGate(
        [0.814, 0.088, 0.099, 0.033],
        colorOk: true,
      );
      expect(blackCloseUp.isBaglog, isTrue);
      expect(blackCloseUp.isValidDiagnosis, isTrue);
      expect(blackCloseUp.label, 'blackmold');

      final scanResult = OnDeviceClassifierService.buildScanResultFromEvaluation(
        evaluation: greenCloseUp,
        rack: 'B',
        column: 3,
      );
      expect(scanResult.isBaglog, isTrue);
      expect(scanResult.isValidDiagnosis, isTrue);
      expect(scanResult.mlLabel, 'greenmold');
      expect(scanResult.severity, ScanSeverity.treatable);
    });

    test('Gerbang 3 mengembalikan Tidak Yakin / Perlu Cek Manual jika confidence rendah', () {
      final eval = evaluateBaglogDualGate([0.22, 0.32, 0.46, 0.81]);

      expect(eval.isBaglog, isTrue);
      expect(eval.isValidDiagnosis, isFalse);
      expect(eval.status, 'Tidak Yakin / Perlu Cek Manual');

      final scanResult = OnDeviceClassifierService.buildScanResultFromEvaluation(
        evaluation: eval,
        rack: 'A',
        column: 2,
      );
      expect(scanResult.isBaglog, isTrue);
      expect(scanResult.isValidDiagnosis, isFalse);
      expect(scanResult.diagnosisName, 'Tidak Yakin / Perlu Cek Manual');
    });

    test('Gerbang 3 meloloskan diagnosa kontaminasi jika totalMold >= 0.58 meski maxConf < 0.48', () {
      final eval = evaluateBaglogDualGate([0.42, 0.25, 0.33, 0.65]);

      expect(eval.isBaglog, isTrue);
      expect(eval.isValidDiagnosis, isTrue);
      expect(eval.label, 'blackmold');

      final scanResult = OnDeviceClassifierService.buildScanResultFromEvaluation(
        evaluation: eval,
        rack: 'C',
        column: 4,
      );
      expect(scanResult.severity, ScanSeverity.mustDiscard);
    });
  });

  group('UI & API Integration for Dual-Gate', () {
    testWidgets('ScanResultSheetContent menampilkan peringatan Perlu Cek Manual saat isValidDiagnosis false',
        (tester) async {
      const uncertain = ScanResult(
        id: 'scan-uncertain',
        diagnosisName: 'Tidak Yakin / Perlu Cek Manual',
        scientificName: '',
        confidence: 0.46,
        infectionLocation: 'Permukaan Baglog',
        severity: ScanSeverity.treatable,
        steps: [
          ScanStep(
            title: 'Foto Ulang Lebih Jelas',
            description: 'Pastikan pencahayaan cukup.',
          ),
        ],
        rack: 'Rak Kumbung A',
        column: 1,
        scannedAt: 'Hari ini, 10:00',
        mlLabel: 'healthy',
        modelVersion: kUnifiedModelVersion,
        probabilities: {
          'blackmold': 0.22,
          'greenmold': 0.32,
          'healthy': 0.46,
        },
        description: 'Keyakinan model di bawah ambang aman.',
        isBaglog: true,
        isValidDiagnosis: false,
        baglogConfidence: 0.81,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScanResultSheetContent(
              result: uncertain,
              onSaveToHistory: (_) {},
              onScanAgain: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tidak Yakin / Perlu Cek Manual'), findsOneWidget);
      expect(find.text('Perlu Cek Manual'), findsAtLeastNWidgets(1));
      expect(
        find.textContaining('81,0%', findRichText: true),
        findsOneWidget,
      );
    });

    test('ScanApiService.predictImage mem-parse flag is_baglog dan is_valid dari backend', () async {
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/health') {
          return http.Response(
            jsonEncode({'data': {'status': 'ok'}}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({
            'data': {
              'is_baglog': false,
              'is_valid': false,
              'status': 'Bukan Baglog — Arahkan kamera ke baglog jamur tiram',
              'baglog_confidence': 0.14,
              'ml_label': 'non_baglog',
              'diagnosis_name': 'Bukan Baglog Jamur Tiram',
              'confidence': 0.14,
              'probabilities': {
                'blackmold': 0.40,
                'greenmold': 0.35,
                'healthy': 0.25,
              },
              'severity': 'treatable',
              'model_version': 'unified-yolo-mobilenetv2-v8',
              'steps': [],
            }
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = ApiClient(baseUrl: 'http://localhost:8000', client: mockHttp);
      final result = await ScanApiService.instance.predictImage(
        bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
        api: api,
      );

      expect(result.isBaglog, isFalse);
      expect(result.isValidDiagnosis, isFalse);
      expect(result.baglogConfidence, closeTo(0.14, 0.0001));
      expect(result.diagnosisName, 'Bukan Baglog Jamur Tiram');
    });

    testWidgets(
      'HistoryDetailScreen menyembunyikan Area / Lokasi Gejala untuk scan kamera dan menampilkannya untuk inspeksi manual',
      (tester) async {
        const cameraItem = HistoryItem(
          id: 'scan-camera-1',
          name: 'Green Mold (Trichoderma sp.)',
          badge: 'Bisa Diobati',
          tone: 'warning',
          when: 'Hari ini, 09:00',
          rack: '1-1-A-1',
          col: 1,
          category: HistorySectionCategory.actionRequired,
          tag: 'Scan Kamera',
          infectionLocation: 'Cincin & Leher Baglog',
          isManual: false,
        );

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: HistoryDetailScreen(
                itemId: 'scan-camera-1',
                fallbackItem: cameraItem,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Area / Lokasi Gejala pada Baglog'), findsNothing);

        const manualItem = HistoryItem(
          id: 'manual-1',
          name: 'Green Mold (Trichoderma sp.)',
          badge: 'Bisa Diobati',
          tone: 'warning',
          when: 'Hari ini, 09:30',
          rack: '1-1-A-2',
          col: 2,
          category: HistorySectionCategory.actionRequired,
          tag: 'Inspeksi Manual',
          infectionLocation: 'Bagian Dasar Baglog',
          isManual: true,
        );

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: HistoryDetailScreen(
                itemId: 'manual-1',
                fallbackItem: manualItem,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Area / Lokasi Gejala pada Baglog'), findsOneWidget);
        expect(find.text('Bagian Dasar Baglog'), findsOneWidget);
      },
    );

    testWidgets(
      'HistoryScreen menyinkronkan jumlah chip kategori saat filter tanggal aktif',
      (tester) async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day, 10, 0);
        // Gunakan tanggal 1 pada bulan ini agar pasti ada di kalender, atau kemarin jika hari ini tanggal 1.
        final emptyDay = today.day > 1 ? 1 : 2;
        final seeded = [
          HistoryItem(
            id: 'h-today-1',
            name: 'Green Mold (Trichoderma sp.)',
            badge: 'Bisa Diobati',
            tone: 'warning',
            when: 'Hari ini, 10:00',
            rack: '1-1-A-1',
            col: 1,
            category: HistorySectionCategory.actionRequired,
            createdAt: today,
          ),
          HistoryItem(
            id: 'h-today-2',
            name: 'Black Mold',
            badge: 'Harus Dibuang',
            tone: 'danger',
            when: 'Hari ini, 10:05',
            rack: '1-1-A-2',
            col: 2,
            category: HistorySectionCategory.actionRequired,
            createdAt: today,
          ),
          HistoryItem(
            id: 'h-today-3',
            name: 'Baglog Sehat Produktif',
            badge: 'Sehat',
            tone: 'success',
            when: 'Hari ini, 10:10',
            rack: '1-1-A-3',
            col: 3,
            category: HistorySectionCategory.recovered,
            createdAt: today,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              historyLocalDataSourceProvider.overrideWithValue(
                _TestHistoryDataSource(seeded),
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(body: HistoryScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Semua Temuan (3)'), findsOneWidget);
        expect(find.text('Perlu Tindakan (2)'), findsOneWidget);
        expect(find.text('Harus Dibuang (1)'), findsOneWidget);

        // Jika hari ini bukan tanggal 1, pilih tanggal 1 bulan ini yang kosong scan.
        // Jika hari ini memang tanggal 1, pilih tanggal 2 (tidak ada di masa depan? Tidak mungkin karena today=1, maka cek filter pencarian tanggal kosong via tombol kalender pada hari sebelumnya).
        if (today.day > 1) {
          await tester.tap(find.byIcon(Icons.calendar_today_rounded));
          await tester.pumpAndSettle();
          await tester.tap(find.text('$emptyDay').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('OK'));
          await tester.pumpAndSettle();

          expect(find.text('Semua Temuan (0)'), findsOneWidget);
          expect(find.text('Perlu Tindakan (0)'), findsOneWidget);
          expect(find.text('Harus Dibuang (0)'), findsOneWidget);
        }
      },
    );
  });
}

class _TestHistoryDataSource extends HistoryLocalDataSource {
  final List<HistoryItem> items;
  _TestHistoryDataSource(this.items);

  @override
  List<HistoryItem> getItems() => List.of(items);
}
