import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:tiram_sehat/features/scan/data/services/on_device_classifier_service.dart';
import 'package:tiram_sehat/features/scan/data/services/tflite_runner.dart';
import 'package:tiram_sehat/features/scan/domain/models/scan_result.dart';

class _FakeTfliteRunner implements TfliteRunner {
  _FakeTfliteRunner(this.outputProbs);

  final List<double> outputProbs;
  Uint8List? lastInputBytes;

  @override
  Future<List<double>> run(Uint8List imageBytes) async {
    lastInputBytes = imageBytes;
    return outputProbs;
  }

  @override
  Future<void> close() async {}
}

Uint8List _makeSolidJpeg(int r, int g, int b, {int width = 64, int height = 48}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodeJpg(image, quality: 95));
}

void main() {
  tearDown(() async {
    await OnDeviceClassifierService.resetForTesting();
  });

  group('TFLite preprocessing & normalization', () {
    test('preprocessImageToRgbBytes menghasilkan 416x416x3 dalam rentang 0..255', () {
      final jpeg = _makeSolidJpeg(30, 160, 45);
      final rgb = preprocessImageToRgbBytes(jpeg, width: 416, height: 416);

      expect(rgb.length, 416 * 416 * 3);

      final floats = rgbBytesToFloat32Input(rgb);
      expect(floats.length, 416 * 416 * 3);
      // JPEG compression sedikit menggeser warna, namun tetap dekat (30, 160, 45)
      expect(floats[0], inInclusiveRange(15.0, 45.0));
      expect(floats[1], inInclusiveRange(145.0, 175.0));
      expect(floats[2], inInclusiveRange(30.0, 60.0));
    });

    test('preprocessImageToRgbBytes melempar FormatException untuk bytes rusak', () {
      expect(
        () => preprocessImageToRgbBytes(
          Uint8List.fromList([1, 2, 3, 4]),
          width: 416,
          height: 416,
        ),
        throwsFormatException,
      );
    });

    test('normalizeProbabilities menerapkan softmax pada logit dan mempertahankan softmax', () {
      final alreadySoftmax = normalizeProbabilities([0.1, 0.7, 0.2]);
      expect(alreadySoftmax[0], closeTo(0.1, 1e-6));
      expect(alreadySoftmax[1], closeTo(0.7, 1e-6));
      expect(alreadySoftmax[2], closeTo(0.2, 1e-6));

      final fromLogits = normalizeProbabilities([-1.0, 2.0, 0.5]);
      final sum = fromLogits.reduce((a, b) => a + b);
      expect(sum, closeTo(1.0, 1e-6));
      expect(fromLogits[1], greaterThan(fromLogits[2]));
      expect(fromLogits[2], greaterThan(fromLogits[0]));
    });
  });

  group('OnDeviceClassifierService v8 offline metadata & mapping', () {
    test('asset model v8, labels.json, dan diseases.json konsisten di disk', () {
      final modelFile = File(OnDeviceClassifierService.modelAssetPath);
      expect(modelFile.existsSync(), isTrue);
      expect(modelFile.lengthSync(), 10954632);

      final labels = (jsonDecode(
        File(OnDeviceClassifierService.labelsAssetPath).readAsStringSync(),
      ) as List)
          .cast<String>();
      expect(labels, ['blackmold', 'greenmold', 'healthy']);

      final diseases = jsonDecode(
        File(OnDeviceClassifierService.diseasesAssetPath).readAsStringSync(),
      ) as List;
      final diseaseLabels = diseases
          .cast<Map<String, dynamic>>()
          .map((d) => d['ml_label'].toString())
          .toSet();
      expect(diseaseLabels, containsAll(['blackmold', 'greenmold', 'healthy']));
    });

    test('classify memetakan probabilitas v8 ke ScanResult lengkap tanpa internet', () async {
      final labels = (jsonDecode(
        File(OnDeviceClassifierService.labelsAssetPath).readAsStringSync(),
      ) as List)
          .cast<String>();
      final diseases = jsonDecode(
        File(OnDeviceClassifierService.diseasesAssetPath).readAsStringSync(),
      ) as List<dynamic>;

      final fakeRunner = _FakeTfliteRunner([0.08, 0.87, 0.05]);
      OnDeviceClassifierService.setTestingOverrides(
        runner: fakeRunner,
        labels: labels,
        diseases: diseases,
      );

      final jpeg = _makeSolidJpeg(30, 150, 40);
      final result = await OnDeviceClassifierService.classify(
        imageBytes: jpeg,
        rack: 'b',
        column: 3,
      );

      expect(fakeRunner.lastInputBytes, isNotNull);
      expect(result.mlLabel, 'greenmold');
      expect(result.diagnosisName, 'Green Mold');
      expect(result.scientificName, 'Trichoderma sp.');
      expect(result.severity, ScanSeverity.treatable);
      expect(result.confidence, closeTo(0.87, 1e-6));
      expect(result.modelVersion, 'mobilenetv2-end2end-v8 (offline)');
      expect(result.probabilities['blackmold'], closeTo(0.08, 1e-6));
      expect(result.probabilities['greenmold'], closeTo(0.87, 1e-6));
      expect(result.probabilities['healthy'], closeTo(0.05, 1e-6));
      expect(result.rack, 'Rak Kumbung B');
      expect(result.column, 3);
      expect(result.steps.length, greaterThanOrEqualTo(3));
      expect(result.description, isNotEmpty);
    });

    test('classify memetakan blackmold sebagai mustDiscard dan healthy sebagai healthy', () async {
      final labels = ['blackmold', 'greenmold', 'healthy'];
      final diseases = jsonDecode(
        File(OnDeviceClassifierService.diseasesAssetPath).readAsStringSync(),
      ) as List<dynamic>;
      final jpeg = _makeSolidJpeg(20, 20, 20);

      OnDeviceClassifierService.setTestingOverrides(
        runner: _FakeTfliteRunner([0.92, 0.05, 0.03]),
        labels: labels,
        diseases: diseases,
      );
      final black = await OnDeviceClassifierService.classify(
        imageBytes: jpeg,
        rack: 'A',
        column: 1,
      );
      expect(black.mlLabel, 'blackmold');
      expect(black.diagnosisName, 'Black Mold');
      expect(black.severity, ScanSeverity.mustDiscard);

      OnDeviceClassifierService.setTestingOverrides(
        runner: _FakeTfliteRunner([0.02, 0.03, 0.95]),
        labels: labels,
        diseases: diseases,
      );
      final healthy = await OnDeviceClassifierService.classify(
        imageBytes: jpeg,
        rack: 'A',
        column: 2,
      );
      expect(healthy.mlLabel, 'healthy');
      expect(healthy.diagnosisName, 'Baglog Sehat Produktif');
      expect(healthy.severity, ScanSeverity.healthy);
    });
  });
}
