import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tiram_sehat/core/components/status_badge.dart';
import 'package:tiram_sehat/features/scan/data/services/on_device_classifier_service.dart';
import 'package:tiram_sehat/features/scan/data/services/tflite_classifier.dart';
import 'package:tiram_sehat/features/scan/domain/models/scan_result.dart';
import 'package:tiram_sehat/features/scan/widgets/scan_result_sheet.dart';

RawPrediction _prediction(List<double> probabilities) {
  var best = 0;
  for (var i = 1; i < probabilities.length; i++) {
    if (probabilities[i] > probabilities[best]) best = i;
  }
  const labels = ['Healthy', 'Mixed_Infected', 'Single_Infected'];
  return RawPrediction(
    label: labels[best],
    confidence: probabilities[best],
    probabilities: probabilities,
  );
}

ScanResult _result({
  required ScanSeverity severity,
  required double confidence,
}) {
  return ScanResult(
    id: 'scan_1',
    diagnosisName:
        severity == ScanSeverity.unknown ? 'Tidak Teridentifikasi' : 'Green Mold',
    scientificName: severity == ScanSeverity.unknown ? '' : 'Trichoderma sp.',
    confidence: confidence,
    infectionLocation: severity == ScanSeverity.unknown
        ? 'Perlu Foto Ulang'
        : 'Permukaan Baglog',
    severity: severity,
    steps: const [
      ScanStep(title: 'Isolasi Baglog', description: 'Pisahkan baglog terdampak.'),
    ],
    rack: 'Rak Kumbung A',
    column: 3,
    scannedAt: 'Hari ini, 10:00',
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Normalisasi output model', () {
    test('probabilitas yang sudah normal dilewat apa adanya', () {
      const probabilities = [0.70, 0.20, 0.10];
      expect(TfliteClassifier.normalize(probabilities), probabilities);
    });

    test('logit diubah menjadi softmax berjumlah 1', () {
      final normalized = TfliteClassifier.normalize(const [-1.0, 0.0, 1.0]);

      expect(normalized.fold<double>(0, (sum, v) => sum + v),
          closeTo(1.0, 1e-6));
      expect(normalized.every((v) => v > 0), isTrue);
      expect(normalized[2], greaterThan(normalized[1]));
      expect(normalized[1], greaterThan(normalized[0]));
    });
  });

  group('Ambang penerimaan deteksi', () {
    test('diterima bila yakin dan unggul jelas atas kelas kedua', () {
      expect(
        OnDeviceClassifierService.isAccepted(
          _prediction(const [0.92, 0.05, 0.03]),
        ),
        isTrue,
      );
    });

    test('ditolak bila keyakinan di bawah 0.60', () {
      expect(
        OnDeviceClassifierService.isAccepted(
          _prediction(const [0.55, 0.30, 0.15]),
        ),
        isFalse,
      );
    });

    test('ditolak bila selisih dua kelas teratas di bawah 0.15', () {
      expect(
        OnDeviceClassifierService.isAccepted(
          _prediction(const [0.62, 0.55, 0.10]),
        ),
        isFalse,
      );
    });

    test('hanya satu kelas tersedia tetap dinilai dari keyakinan', () {
      expect(
        OnDeviceClassifierService.isAccepted(
          RawPrediction(
            label: 'Healthy',
            confidence: 0.80,
            probabilities: const [0.80],
          ),
        ),
        isTrue,
      );
      expect(
        OnDeviceClassifierService.isAccepted(
          RawPrediction(
            label: 'Healthy',
            confidence: 0.40,
            probabilities: const [0.40],
          ),
        ),
        isFalse,
      );
    });
  });

  group('Sheet hasil scan', () {
    testWidgets(
      'hasil unknown menampilkan badge, tombol foto ulang, dan tanpa simpan',
      (tester) async {
        var saved = false;
        var retaken = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ScanResultSheetContent(
                result: _result(
                  severity: ScanSeverity.unknown,
                  confidence: 0.42,
                ),
                onSaveToHistory: (_) => saved = true,
                onScanAgain: () => retaken = true,
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.widgetWithText(StatusBadge, 'Tidak Teridentifikasi'),
          findsOneWidget,
        );
        expect(find.text('HASIL PEMINDAIAN'), findsOneWidget);
        expect(find.text('Perbandingan Visual Lapangan'), findsNothing);
        expect(find.text('Simpan ke Riwayat Scan'), findsNothing);
        expect(find.text('Foto Ulang'), findsOneWidget);

        await tester.ensureVisible(find.text('Foto Ulang'));
        await tester.pump();
        await tester.tap(find.text('Foto Ulang'));
        expect(retaken, isTrue);
        expect(saved, isFalse);
      },
    );

    testWidgets('hasil valid tetap bisa disimpan ke riwayat',
        (tester) async {
      var saved = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScanResultSheetContent(
              result: _result(
                severity: ScanSeverity.treatable,
                confidence: 0.91,
              ),
              onSaveToHistory: (_) => saved = true,
              onScanAgain: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Bisa Diobati'), findsOneWidget);
      expect(find.text('Simpan ke Riwayat Scan'), findsOneWidget);
      expect(find.text('Foto Ulang'), findsNothing);

      final locationFields = find.byType(TextField);
      await tester.ensureVisible(locationFields.at(0));
      await tester.pump();
      await tester.enterText(locationFields.at(0), '1');
      await tester.enterText(locationFields.at(1), '2');
      await tester.enterText(locationFields.at(2), '3');
      await tester.enterText(locationFields.at(3), '4');
      await tester.ensureVisible(find.text('Simpan ke Riwayat Scan'));
      await tester.pump();
      await tester.tap(find.text('Simpan ke Riwayat Scan'));
      expect(saved, isTrue);
    });

    testWidgets('label keyakinan mengikuti skor model, bukan klaim tetap',
        (tester) async {
      Future<void> pumpWithConfidence(double confidence) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ScanResultSheetContent(
                result: _result(
                  severity: ScanSeverity.healthy,
                  confidence: confidence,
                ),
                onSaveToHistory: (_) {},
                onScanAgain: () {},
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await pumpWithConfidence(0.92);
      expect(find.text('Keyakinan Tinggi'), findsOneWidget);
      expect(find.text('Sangat Akurat'), findsNothing);

      await pumpWithConfidence(0.70);
      expect(find.text('Keyakinan Sedang'), findsOneWidget);

      await pumpWithConfidence(0.40);
      expect(find.text('Keyakinan Rendah'), findsOneWidget);
    });
  });
}
