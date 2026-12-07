import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../domain/models/scan_result.dart';
import 'tflite_runner.dart';

class PredictionResult {
  final String label;
  final double confidence;
  final Map<String, double> probabilities;

  const PredictionResult({
    required this.label,
    required this.confidence,
    required this.probabilities,
  });
}

/// Layanan klasifikasi baglog jamur tiram 100% offline langsung di perangkat
/// menggunakan model TFLite MobileNetV2 end-to-end v8 (`416x416x3` -> 3 kelas).
class OnDeviceClassifierService {
  static const String modelAssetPath =
      'assets/models/tiramsehat_mobilenetv2.tflite';
  static const String labelsAssetPath = 'assets/models/labels.json';
  static const String diseasesAssetPath = 'assets/models/diseases.json';
  static const String modelVersion = 'mobilenetv2-end2end-v8';

  static const List<String> defaultLabels = [
    'blackmold',
    'greenmold',
    'healthy',
  ];

  static List<dynamic>? _cachedDiseases;
  static List<String>? _cachedLabels;
  static TfliteRunner? _runner;
  static Future<void>? _metadataInitFuture;
  static Future<TfliteRunner>? _runnerInitFuture;

  /// Apakah interpreter TFLite on-device sudah siap di memori.
  static bool get isModelReady => _runner != null;

  /// Memuat metadata offline (`labels.json` & `diseases.json`) dari assets.
  static Future<void> _ensureMetadataLoaded() {
    return _metadataInitFuture ??= _loadMetadata();
  }

  static Future<void> _loadMetadata() async {
    try {
      final labelsString = await rootBundle.loadString(labelsAssetPath);
      final decoded = jsonDecode(labelsString) as List<dynamic>;
      _cachedLabels = decoded.map((e) => e.toString()).toList(growable: false);
    } catch (_) {
      _cachedLabels = List<String>.from(defaultLabels);
    }

    try {
      final diseasesString = await rootBundle.loadString(diseasesAssetPath);
      _cachedDiseases = jsonDecode(diseasesString) as List<dynamic>;
    } catch (_) {
      _cachedDiseases = const [];
    }
  }

  /// Memuat model TFLite v8 + metadata penyakit ke memori secara lazy & aman
  /// dari pemanggilan paralel.
  static Future<void> init({int threads = 4}) async {
    await _ensureMetadataLoaded();
    if (kIsWeb) return;
    await _ensureRunner(threads: threads);
  }

  static Future<TfliteRunner> _ensureRunner({int threads = 4}) {
    if (_runner != null) {
      return Future.value(_runner!);
    }

    final existing = _runnerInitFuture;
    if (existing != null) {
      return existing;
    }

    final future = () async {
      final rawAsset = await rootBundle.load(modelAssetPath);
      final modelBytes = rawAsset.buffer.asUint8List(
        rawAsset.offsetInBytes,
        rawAsset.lengthInBytes,
      );
      final runner = await createTfliteRunner(
        modelBytes: modelBytes,
        threads: threads,
      );
      _runner = runner;
      return runner;
    }();

    _runnerInitFuture = future.catchError((Object err, StackTrace st) {
      _runnerInitFuture = null;
      Error.throwWithStackTrace(err, st);
    });

    return _runnerInitFuture!;
  }

  /// Menjalankan klasifikasi on-device secara penuh offline dari bytes foto.
  ///
  /// Melempar [UnsupportedError] bila perangkat tidak memiliki runtime TFLite
  /// native (misalnya Web).
  static Future<ScanResult> classify({
    required Uint8List? imageBytes,
    required String rack,
    required int column,
  }) async {
    if (imageBytes == null || imageBytes.isEmpty) {
      throw const FormatException('Gambar kosong atau tidak tersedia.');
    }

    await _ensureMetadataLoaded();
    final prediction = await _runInference(imageBytes);

    final diseaseData = _findDisease(prediction.label);

    final severityStr =
        ((diseaseData?['severity'] as String?) ?? _defaultSeverity(prediction.label))
            .toLowerCase();
    final ScanSeverity severity = severityStr == 'healthy'
        ? ScanSeverity.healthy
        : severityStr == 'must_discard'
            ? ScanSeverity.mustDiscard
            : ScanSeverity.treatable;

    final rawSteps = (diseaseData?['steps'] as List<dynamic>?) ?? const [];
    final steps = rawSteps
        .whereType<Map<String, dynamic>>()
        .map(
          (s) => ScanStep(
            title: s['title']?.toString() ?? '',
            description: s['description']?.toString() ?? '',
          ),
        )
        .where((s) => s.title.isNotEmpty || s.description.isNotEmpty)
        .toList(growable: false);

    final now = DateTime.now();
    final hour = now.hour.toString().padLeft(2, '0');
    final minute = now.minute.toString().padLeft(2, '0');
    final scannedAtStr = 'Hari ini, $hour:$minute';
    final scanId = 'scan_${now.millisecondsSinceEpoch}';

    final trimmedRack = rack.trim();
    final formattedRack = trimmedRack.isEmpty
        ? 'Rak Kumbung'
        : trimmedRack.toLowerCase().startsWith('rak')
            ? trimmedRack
            : 'Rak Kumbung ${trimmedRack.toUpperCase()}';

    return ScanResult(
      id: scanId,
      diagnosisName:
          diseaseData?['name']?.toString() ?? _fallbackTitle(prediction.label),
      scientificName: diseaseData?['scientific_name']?.toString() ?? '',
      confidence: prediction.confidence,
      infectionLocation:
          diseaseData?['location_hint']?.toString() ?? 'Permukaan Baglog',
      severity: severity,
      steps: steps.isNotEmpty
          ? steps
          : const [
              ScanStep(
                title: 'Periksa Kondisi Baglog',
                description:
                    'Amati perkembangan miselium dan isolasi baglog jika menunjukkan tanda penyebaran spora.',
              ),
            ],
      rack: formattedRack,
      column: column,
      scannedAt: scannedAtStr,
      mlLabel: prediction.label,
      modelVersion: '$modelVersion (offline)',
      probabilities: prediction.probabilities,
      description: diseaseData?['description']?.toString(),
    );
  }

  static Future<PredictionResult> _runInference(Uint8List bytes) async {
    final runner = await _ensureRunner();
    final probs = await runner.run(bytes);
    if (probs.isEmpty) {
      throw StateError('Model TFLite mengembalikan output kosong.');
    }

    final labels = _cachedLabels ?? defaultLabels;
    var bestIdx = 0;
    var bestScore = probs[0];
    for (var i = 1; i < probs.length; i++) {
      if (probs[i] > bestScore) {
        bestScore = probs[i];
        bestIdx = i;
      }
    }

    final label =
        bestIdx < labels.length ? labels[bestIdx] : 'class_$bestIdx';
    final probabilities = <String, double>{};
    for (var i = 0; i < probs.length; i++) {
      final key = i < labels.length ? labels[i] : 'class_$i';
      probabilities[key] =
          double.parse(probs[i].clamp(0.0, 1.0).toStringAsFixed(6));
    }

    return PredictionResult(
      label: label,
      confidence: bestScore.clamp(0.0, 1.0),
      probabilities: probabilities,
    );
  }

  static Map<String, dynamic>? _findDisease(String mlLabel) {
    final diseases = _cachedDiseases;
    if (diseases == null) return null;
    final target = mlLabel.trim().toLowerCase();

    for (final item in diseases) {
      if (item is! Map<String, dynamic>) continue;
      final primary = item['ml_label']?.toString().trim().toLowerCase();
      if (primary == target) return item;

      final aliases = item['aliases'];
      if (aliases is List) {
        for (final alias in aliases) {
          if (alias.toString().trim().toLowerCase() == target) {
            return item;
          }
        }
      }
    }
    return null;
  }

  static String _defaultSeverity(String label) {
    return switch (label.trim().toLowerCase()) {
      'healthy' => 'healthy',
      'blackmold' || 'black_mold' || 'black_bread_mold' => 'must_discard',
      _ => 'treatable',
    };
  }

  static String _fallbackTitle(String label) {
    return switch (label.trim().toLowerCase()) {
      'healthy' => 'Baglog Sehat Produktif',
      'greenmold' || 'green_mold' => 'Green Mold',
      'blackmold' || 'black_mold' || 'black_bread_mold' => 'Black Mold',
      _ => label,
    };
  }

  /// Melepaskan interpreter TFLite dari memori.
  static Future<void> dispose() async {
    final runner = _runner;
    _runner = null;
    _runnerInitFuture = null;
    if (runner != null) {
      await runner.close();
    }
  }

  /// Helper khusus unit test untuk menyuntikkan runner & metadata tiruan.
  @visibleForTesting
  static void setTestingOverrides({
    TfliteRunner? runner,
    List<String>? labels,
    List<dynamic>? diseases,
  }) {
    _runner = runner;
    _runnerInitFuture = runner != null ? Future.value(runner) : null;
    if (labels != null) _cachedLabels = labels;
    if (diseases != null) _cachedDiseases = diseases;
    if (labels != null || diseases != null) {
      _metadataInitFuture = Future.value();
    }
  }

  @visibleForTesting
  static Future<void> resetForTesting() async {
    await dispose();
    _cachedLabels = null;
    _cachedDiseases = null;
    _metadataInitFuture = null;
  }
}
