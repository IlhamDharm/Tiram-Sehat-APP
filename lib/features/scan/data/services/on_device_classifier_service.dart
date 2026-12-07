import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/models/scan_result.dart';
import 'tflite_classifier.dart';

/// Ambang penerimaan hasil deteksi. Model di bawah ini dianggap ragu dan
/// hasilnya ditolak, bukan dipaksa masuk ke salah satu kelas.
const double kMinDetectionConfidence = 0.60;

/// Selisih minimal antara kelas terbaik dan kelas kedua. Tanpa syarat ini
/// model yang hampir seri antara dua kelas tetap dianggap ragu.
const double kMinDetectionMargin = 0.15;

class OnDeviceClassifierService {
  static List<dynamic>? _cachedDiseases;

  /// Memuat katalog penyakit offline dari aset.
  static Future<void> init() async {
    if (_cachedDiseases != null) return;

    try {
      final diseasesString =
          await rootBundle.loadString('assets/models/diseases.json');
      _cachedDiseases = jsonDecode(diseasesString) as List<dynamic>;
    } catch (_) {
      _cachedDiseases = [];
    }
  }

  /// Memuat model lebih awal agar scan pertama tidak menunggu inisialisasi.
  static Future<void> warmup() async {
    if (kIsWeb) return;
    try {
      await TfliteClassifier.instance.load();
    } catch (e) {
      debugPrint('TFLite warmup gagal: $e');
    }
  }

  /// Menjalankan klasifikasi on-device dari bytes foto kamera.
  ///
  /// Melempar [ClassifierException] bila model/foto bermasalah agar UI bisa
  /// menampilkan kegagalan, bukan hasil tebakan.
  static Future<ScanResult> classify({
    required Uint8List? imageBytes,
    required String rack,
    required int column,
  }) async {
    await init();

    final prediction = await TfliteClassifier.instance.predict(imageBytes);

    final accepted = isAccepted(prediction);
    if (!accepted) {
      debugPrint(
        'Scan ditolak: label=${prediction.label} '
        'confidence=${prediction.confidence}',
      );
      return _unidentifiedResult(prediction.confidence, rack, column);
    }

    final diseaseData = _findDisease(prediction.label);
    if (diseaseData == null) {
      debugPrint('Label model "${prediction.label}" tidak ada di diseases.json');
      return _unidentifiedResult(prediction.confidence, rack, column);
    }

    final severity = _severityOf(diseaseData['severity'] as String?);

    return ScanResult(
      id: 'scan_${DateTime.now().millisecondsSinceEpoch}',
      diagnosisName: diseaseData['name'] as String? ?? prediction.label,
      scientificName: diseaseData['scientific_name'] as String? ?? '',
      confidence: prediction.confidence,
      infectionLocation:
          diseaseData['location_hint'] as String? ?? 'Permukaan Baglog',
      severity: severity,
      steps: _stepsOf(diseaseData),
      rack: rack.startsWith('Rak') ? rack : 'Rak Kumbung ${rack.toUpperCase()}',
      column: column,
      scannedAt: _nowLabel(),
    );
  }

  /// Model diterima hanya bila yakin pada kelas teratas dan unggul jelas
  /// atas kelas kedua.
  static bool isAccepted(RawPrediction prediction) {
    if (prediction.confidence < kMinDetectionConfidence) return false;

    final probabilities = List<double>.from(prediction.probabilities)
      ..sort((a, b) => b.compareTo(a));
    if (probabilities.length < 2) return true;

    return probabilities[0] - probabilities[1] >= kMinDetectionMargin;
  }

  static ScanResult _unidentifiedResult(
    double confidence,
    String rack,
    int column,
  ) {
    return ScanResult(
      id: 'scan_${DateTime.now().millisecondsSinceEpoch}',
      diagnosisName: 'Tidak Teridentifikasi',
      scientificName: '',
      confidence: confidence,
      infectionLocation: 'Perlu Foto Ulang',
      severity: ScanSeverity.unknown,
      steps: const [
        ScanStep(
          title: 'Foto Ulang Baglog',
          description:
              'Dekatkan kamera 15-20 cm dari permukaan baglog dan pastikan '
              'seluruh area bercak berada dalam frame.',
        ),
        ScanStep(
          title: 'Perbaiki Pencahayaan',
          description:
              'Hindari silau dan bayangan. Cahaya terang merata membuat '
              'tekstur miselium dan spora lebih jelas terbaca.',
        ),
        ScanStep(
          title: 'Gunakan Inspeksi Manual',
          description:
              'Jika foto tetap tidak terbaca, catat temuan lewat halaman '
              'Inspeksi Manual agar riwayat tetap lengkap.',
        ),
      ],
      rack: rack.startsWith('Rak') ? rack : 'Rak Kumbung ${rack.toUpperCase()}',
      column: column,
      scannedAt: _nowLabel(),
    );
  }

  static ScanSeverity _severityOf(String? raw) {
    final severityStr = (raw ?? 'treatable').toLowerCase();
    return switch (severityStr) {
      'healthy' => ScanSeverity.healthy,
      'must_discard' => ScanSeverity.mustDiscard,
      _ => ScanSeverity.treatable,
    };
  }

  static List<ScanStep> _stepsOf(Map<String, dynamic> diseaseData) {
    final rawSteps = (diseaseData['steps'] as List<dynamic>?) ?? [];
    final steps = rawSteps
        .map(
          (step) => ScanStep(
            title: step['title'] as String? ?? '',
            description: step['description'] as String? ?? '',
          ),
        )
        .where((step) => step.title.isNotEmpty)
        .toList();

    if (steps.isNotEmpty) return steps;

    return const [
      ScanStep(
        title: 'Periksa Kondisi Baglog',
        description:
            'Amati perkembangan miselium dan isolasi baglog jika menunjukkan '
            'tanda penyebaran spora.',
      ),
    ];
  }

  static String _nowLabel() {
    final now = DateTime.now();
    final hour = now.hour.toString().padLeft(2, '0');
    final minute = now.minute.toString().padLeft(2, '0');
    return 'Hari ini, $hour:$minute';
  }

  static Map<String, dynamic>? _findDisease(String mlLabel) {
    final diseases = _cachedDiseases;
    if (diseases == null) return null;
    for (final item in diseases) {
      if (item is Map<String, dynamic> && item['ml_label'] == mlLabel) {
        return item;
      }
    }
    return null;
  }
}
