import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:tiram_sehat/features/scan/data/services/on_device_classifier_service.dart';
import 'package:tiram_sehat/features/scan/domain/models/scan_result.dart';

void main() {
  tearDown(() {
    OnDeviceClassifierService.setTestingDiseases(null);
  });

  group('OnDeviceClassifierService unified v8.8.1 offline metadata & mapping', () {
    test('asset model v8.8.1, labels.json, dan diseases.json konsisten di disk', () {
      final modelFile = File(OnDeviceClassifierService.modelAssetPath);
      expect(modelFile.existsSync(), isTrue);
      expect(modelFile.lengthSync(), 11208112);
      expect(kUnifiedModelVersion, 'unified-yolo-mobilenetv2-v8.8.1');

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

    test('buildScanResultFromEvaluation memetakan greenmold, blackmold, dan healthy dari metadata', () {
      final diseases = jsonDecode(
        File(OnDeviceClassifierService.diseasesAssetPath).readAsStringSync(),
      ) as List<dynamic>;
      OnDeviceClassifierService.setTestingDiseases(diseases);

      final greenEval = evaluateBaglogDualGate([0.08, 0.87, 0.05, 0.90]);
      final green = OnDeviceClassifierService.buildScanResultFromEvaluation(
        evaluation: greenEval,
        rack: 'b',
        column: 3,
      );
      expect(green.mlLabel, 'greenmold');
      expect(green.diagnosisName, 'Green Mold');
      expect(green.scientificName, 'Trichoderma sp.');
      expect(green.severity, ScanSeverity.treatable);
      expect(green.confidence, closeTo(0.87, 1e-6));
      expect(green.modelVersion, kUnifiedModelVersion);
      expect(green.rack, 'Rak Kumbung B');
      expect(green.column, 3);
      expect(green.steps.length, greaterThanOrEqualTo(3));
      expect(green.description, isNotEmpty);

      final blackEval = evaluateBaglogDualGate([0.92, 0.05, 0.03, 0.85]);
      final black = OnDeviceClassifierService.buildScanResultFromEvaluation(
        evaluation: blackEval,
        rack: 'A',
        column: 1,
      );
      expect(black.mlLabel, 'blackmold');
      expect(black.diagnosisName, 'Black Mold');
      expect(black.severity, ScanSeverity.mustDiscard);

      final healthyEval = evaluateBaglogDualGate([0.02, 0.03, 0.95, 0.91]);
      final healthy = OnDeviceClassifierService.buildScanResultFromEvaluation(
        evaluation: healthyEval,
        rack: 'A',
        column: 2,
      );
      expect(healthy.mlLabel, 'healthy');
      expect(healthy.diagnosisName, 'Baglog Sehat Produktif');
      expect(healthy.severity, ScanSeverity.healthy);
    });
  });
}
