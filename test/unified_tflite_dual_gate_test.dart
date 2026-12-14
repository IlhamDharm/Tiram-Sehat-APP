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

Uint8List _encodeTexturedPng({
  required int width,
  required int height,
  required int baseGray,
  required int contrast,
}) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final delta = ((x + y).isEven) ? contrast : -contrast;
      final v = (baseGray + delta).clamp(0, 255);
      image.setPixelRgb(x, y, v, (v * 0.92).round(), (v * 0.80).round());
    }
  }
  return Uint8List.fromList(img.encodePng(image));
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

  group('Lapis 1A Color & Neon-Green Guard (isPlausibleBaglogColor)', () {
    test('menolak latar biru/cyan (e-KTP), merah/pink/oranye menyala, dan hijau neon (ember)', () {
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

      final vividRedOrange = _encodeTestImage(
        width: 416,
        height: 416,
        r: 230,
        g: 75,
        b: 45,
      );
      expect(prepareUnifiedModelInput(vividRedOrange).colorOk, isFalse);

      final neonGreenBucket = _encodeTestImage(
        width: 416,
        height: 416,
        r: 40,
        g: 205,
        b: 55,
      );
      final neonPrepared = prepareUnifiedModelInput(neonGreenBucket);
      expect(neonPrepared.colorOk, isFalse);
      expect(neonPrepared.rejectionReason, contains('hijau neon'));

      final warmSawdust = _encodeTestImage(
        width: 416,
        height: 416,
        r: 235,
        g: 200,
        b: 145,
      );
      expect(prepareUnifiedModelInput(warmSawdust).colorOk, isTrue);
    });

    test('meloloskan warna natural baglog (serbuk kayu gelap, putih miselium, trichoderma alami, black mold)', () {
      final earlyDarkSawdust = _encodeTestImage(
        width: 416,
        height: 416,
        r: 95,
        g: 72,
        b: 52,
      );
      expect(prepareUnifiedModelInput(earlyDarkSawdust).colorOk, isTrue);

      final whiteMycelium = _encodeTestImage(
        width: 416,
        height: 416,
        r: 230,
        g: 226,
        b: 218,
      );
      expect(prepareUnifiedModelInput(whiteMycelium).colorOk, isTrue);

      final greenMoldDark = _encodeTestImage(
        width: 416,
        height: 416,
        r: 45,
        g: 135,
        b: 60,
      );
      expect(prepareUnifiedModelInput(greenMoldDark).colorOk, isTrue);

      final greenMoldTrichoderma = _encodeTestImage(
        width: 416,
        height: 416,
        r: 88,
        g: 128,
        b: 102,
      );
      expect(prepareUnifiedModelInput(greenMoldTrichoderma).colorOk, isTrue);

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

  group('Lapis 1B Micro-Texture Grain Guard (computeMicroTextureGrain)', () {
    test('menolak permukaan polos/halus dan meloloskan tekstur serbuk kayu', () {
      final smoothBytes = _encodeTexturedPng(
        width: 416,
        height: 416,
        baseGray: 180,
        contrast: 0,
      );
      final smoothPrepared = prepareUnifiedModelInput(smoothBytes);
      expect(smoothPrepared.colorOk, isTrue);
      expect(smoothPrepared.grainOk, isFalse);
      expect(smoothPrepared.grainScore, lessThan(kMinGrainScore));
      expect(smoothPrepared.rejectionReason, contains('Permukaan terlalu halus'));

      final texturedBytes = _encodeTexturedPng(
        width: 416,
        height: 416,
        baseGray: 135,
        contrast: 18,
      );
      final texturedPrepared = prepareUnifiedModelInput(texturedBytes);
      expect(texturedPrepared.colorOk, isTrue);
      expect(texturedPrepared.grainOk, isTrue);
      expect(texturedPrepared.grainScore, greaterThanOrEqualTo(kMinGrainScore));
      expect(texturedPrepared.rejectionReason, isNull);
    });
  });

  group('Lapis 2 & 3 Unified Gate v8.8.1 Validation [1, 4]', () {
    test('menolak objek ber-skor rendah, permukaan halus, serta warna asing/neon', () {
      // Skor tinggi tetap ditolak jika Lapis 1 Color/Neon-Green Guard gagal
      final colorRejected = evaluateBaglogDualGate(
        [0.10, 0.80, 0.10, 0.34],
        colorOk: false,
        grainOk: true,
      );
      expect(colorRejected.colorOk, isFalse);
      expect(colorRejected.isBaglog, isFalse);
      expect(colorRejected.isValidDiagnosis, isFalse);
      expect(colorRejected.status, contains('Bukan Baglog'));

      // Permukaan halus (grain < 2.60) tetap ditolak meski probabilitas tinggi
      final grainRejected = evaluateBaglogDualGate(
        [0.01, 0.02, 0.97, 0.45],
        colorOk: true,
        grainOk: false,
        grainScore: 2.24,
      );
      expect(grainRejected.grainOk, isFalse);
      expect(grainRejected.isBaglog, isFalse);
      expect(grainRejected.status, contains('Permukaan terlalu halus'));

      // Skor baglog < 0.14 ditolak meski probabilitas kelas tinggi
      final belowCloseUpFloor = evaluateBaglogDualGate(
        [0.92, 0.04, 0.04, 0.10],
        colorOk: true,
        grainOk: true,
      );
      expect(belowCloseUpFloor.isBaglog, isFalse);
      expect(belowCloseUpFloor.isValidDiagnosis, isFalse);

      // Skor baglog pada [0.14, 0.22) dengan top1/margin lemah tidak lolos Close-Up Gate
      final weakCloseUp = evaluateBaglogDualGate(
        [0.25, 0.50, 0.25, 0.16],
        colorOk: true,
        grainOk: true,
      );
      expect(weakCloseUp.isBaglog, isFalse);

      // Kasus e-KTP/Rubik dengan colorOk false atau skor 0.0% ditolak
      final rubikColorRejected = evaluateBaglogDualGate(
        [0.258, 0.134, 0.608, 0.0],
        colorOk: false,
      );
      expect(rubikColorRejected.isBaglog, isFalse);
      final rubikScoreRejected = evaluateBaglogDualGate(
        [0.258, 0.134, 0.608, 0.0],
        colorOk: true,
      );
      expect(rubikScoreRejected.isBaglog, isFalse);
    });

    test('jalur Unified Main Gate (>= 0.22) & Close-Up Gate (>= 0.14) bekerja sesuai ambang v8.8.1', () {
      // Main Gate (>= 0.22) meloloskan baglog meski margin berada di ambang standar
      final mainGatePass = evaluateBaglogDualGate(
        [0.05, 0.60, 0.35, 0.24],
        colorOk: true,
        grainOk: true,
      );
      expect(mainGatePass.isBaglog, isTrue);
      expect(mainGatePass.isValidDiagnosis, isTrue);
      expect(mainGatePass.label, 'greenmold');

      // Close-Up Mold: baglogConf 0.16 >= 0.14, top1 0.78 >= 0.65, margin 0.64 >= 0.35
      final greenCloseUp = evaluateBaglogDualGate(
        [0.08, 0.78, 0.14, 0.16],
        colorOk: true,
        grainOk: true,
      );
      expect(greenCloseUp.isBaglog, isTrue);
      expect(greenCloseUp.isValidDiagnosis, isTrue);
      expect(greenCloseUp.label, 'greenmold');

      // Close-Up Healthy: pola healthy-4 (bg=0.209 >= 0.14, hl=0.998 >= 0.82, margin>=0.60)
      final healthyCloseUp = evaluateBaglogDualGate(
        [0.001, 0.001, 0.998, 0.209],
        colorOk: true,
        grainOk: true,
      );
      expect(healthyCloseUp.isBaglog, isTrue);
      expect(healthyCloseUp.isValidDiagnosis, isTrue);
      expect(healthyCloseUp.label, 'healthy');

      // Close-Up Mold sum fallback: baglogConf 0.16, totalMold 0.88 >= 0.80, margin 0.28 >= 0.25
      final moldSumCloseUp = evaluateBaglogDualGate(
        [0.58, 0.30, 0.12, 0.16],
        colorOk: true,
        grainOk: true,
      );
      expect(moldSumCloseUp.isBaglog, isTrue);
      expect(moldSumCloseUp.isValidDiagnosis, isTrue);
      expect(moldSumCloseUp.label, 'blackmold');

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

    test('Gerbang 3 meloloskan Rules 1-3 & Opsi A, serta menandai kasus ambigu sebagai Perlu Cek Manual', () {
      // Rule 2 (best != healthy, top1 >= 0.50, totalMold >= 0.60, margin >= 0.14) -> pola 7.jpeg
      final rule2Eval = evaluateBaglogDualGate([0.246, 0.500, 0.254, 0.793]);
      expect(rule2Eval.isBaglog, isTrue);
      expect(rule2Eval.isValidDiagnosis, isTrue);
      expect(rule2Eval.label, 'greenmold');

      // Rule 3 (best != healthy, totalMold >= 0.65, margin >= 0.20)
      final rule3Eval = evaluateBaglogDualGate([0.215, 0.495, 0.290, 0.65]);
      expect(rule3Eval.isBaglog, isTrue);
      expect(rule3Eval.isValidDiagnosis, isTrue);
      expect(rule3Eval.label, 'greenmold');

      // Opsi A (best != healthy, totalMold >= 0.72, totalMold - healthy >= 0.45, margin >= 0.10) -> pola blck3.jpg
      final opsiAEval = evaluateBaglogDualGate([0.3214, 0.4524, 0.2262, 0.8770]);
      expect(opsiAEval.isBaglog, isTrue);
      expect(opsiAEval.isValidDiagnosis, isTrue);
      expect(opsiAEval.label, 'greenmold');

      // Kasus ambigu (10.jpeg, 9.jpeg, dan Healthy ragu) -> Tidak Yakin / Perlu Cek Manual
      for (final ambiguous in const [
        [0.206, 0.453, 0.341, 0.876],
        [0.066, 0.367, 0.567, 0.741],
        [0.22, 0.32, 0.46, 0.81],
      ]) {
        final uncertainEval = evaluateBaglogDualGate(ambiguous);
        expect(uncertainEval.isBaglog, isTrue);
        expect(uncertainEval.isValidDiagnosis, isFalse);
        expect(uncertainEval.status, 'Tidak Yakin / Perlu Cek Manual');
      }

      final uncertainResult =
          OnDeviceClassifierService.buildScanResultFromEvaluation(
        evaluation: evaluateBaglogDualGate([0.206, 0.453, 0.341, 0.876]),
        rack: 'A',
        column: 2,
      );
      expect(uncertainResult.isBaglog, isTrue);
      expect(uncertainResult.isValidDiagnosis, isFalse);
      expect(uncertainResult.diagnosisName, 'Tidak Yakin / Perlu Cek Manual');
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
              'model_version': 'unified-yolo-mobilenetv2-v8.8.1',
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
