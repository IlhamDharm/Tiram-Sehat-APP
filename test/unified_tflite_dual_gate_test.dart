import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:tiram_sehat/core/network/api_client.dart';
import 'package:tiram_sehat/core/services/scan_api_service.dart';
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

  group('Dual-Gate Validation Logic [1, 4]', () {
    test('Gerbang 1 menolak benda selain baglog saat baglogConf < 0.30 dan bukan close-up meyakinkan', () {
      final eval = evaluateBaglogDualGate([0.45, 0.35, 0.20, 0.15]);

      expect(eval.isBaglog, isFalse);
      expect(eval.isValidDiagnosis, isFalse);
      expect(eval.baglogConfidence, closeTo(0.15, 0.0001));
      expect(eval.status, contains('Bukan Baglog'));

      final scanResult = OnDeviceClassifierService.buildScanResultFromEvaluation(
        evaluation: eval,
        rack: 'A',
        column: 1,
      );
      expect(scanResult.isBaglog, isFalse);
      expect(scanResult.isValidDiagnosis, isFalse);
      expect(scanResult.diagnosisName, 'Bukan Baglog Jamur Tiram');
    });

    test('Gerbang 1 meloloskan close-up baglog saat top1 >= 0.68 dan margin >= 0.35', () {
      final eval = evaluateBaglogDualGate([0.08, 0.78, 0.14, 0.12]);

      expect(eval.isBaglog, isTrue);
      expect(eval.isValidDiagnosis, isTrue);
      expect(eval.label, 'greenmold');

      final scanResult = OnDeviceClassifierService.buildScanResultFromEvaluation(
        evaluation: eval,
        rack: 'B',
        column: 3,
      );
      expect(scanResult.isBaglog, isTrue);
      expect(scanResult.isValidDiagnosis, isTrue);
      expect(scanResult.mlLabel, 'greenmold');
      expect(scanResult.severity, ScanSeverity.treatable);
    });

    test('Gerbang 2 mengembalikan Tidak Yakin / Perlu Cek Manual jika confidence rendah', () {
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

    test('Gerbang 2 meloloskan diagnosa kontaminasi jika totalMold >= 0.58 meski maxConf < 0.48', () {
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
              onSaveToHistory: (_, _) {},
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
  });
}
