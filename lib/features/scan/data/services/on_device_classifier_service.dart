import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/models/scan_result.dart';
import 'tflite_dual_gate.dart';
import 'tflite_runner_stub.dart'
    if (dart.library.io) 'tflite_runner_io.dart' as runner;

export 'tflite_dual_gate.dart';

/// Layanan klasifikasi baglog jamur tiram secara on-device menggunakan model
/// TFLite unified YOLOv8n + MobileNetV2 v8.8.1 (`[1, 416, 416, 3]` -> `[1, 4]`).
class OnDeviceClassifierService {
  static const String modelAssetPath = kUnifiedModelAssetPath;
  static const String labelsAssetPath = 'assets/models/labels.json';
  static const String diseasesAssetPath = 'assets/models/diseases.json';

  static List<dynamic>? _cachedDiseases;
  static Uint8List? _cachedModelBytes;

  static const Map<String, Map<String, dynamic>> _builtinFallbackMetadata = {
    'blackmold': {
      'name': 'Black Mold',
      'scientific_name': 'Mucor sp. / Rhizopus sp.',
      'severity': 'must_discard',
      'location_hint': 'Permukaan & Substrat Baglog',
      'description':
          'Kontaminasi jamur hitam (Black Mold) dengan spora agresif yang cepat menyebar melalui udara. Wajib segera dibuang agar tidak menulari seisi kumbung.',
      'steps': [
        {
          'title': 'Isolasi Segera dengan Plastik',
          'description':
              'Tutup baglog rapat dengan plastik sebelum dipindahkan agar spora hitam tidak berterbangan di dalam kumbung.',
        },
        {
          'title': 'Musnahkan Jauh dari Kumbung',
          'description':
              'Segera buang atau bakar jauh dari area budidaya kumbung. Jangan biarkan menumpuk di sekitar kumbung.',
        },
      ],
    },
    'greenmold': {
      'name': 'Green Mold',
      'scientific_name': 'Trichoderma sp.',
      'severity': 'treatable',
      'location_hint': 'Cincin & Leher Baglog',
      'description':
          'Kontaminasi jamur hijau (Trichoderma sp.) pada permukaan atau leher baglog. Masih dapat ditangani melalui karantina dan tindakan kuratif.',
      'steps': [
        {
          'title': 'Pindahkan ke Rak Karantina',
          'description':
              'Segera pisahkan baglog dari rak utama kumbung untuk mencegah penularan spora via sirkulasi udara lembap.',
        },
        {
          'title': 'Kerik Lembut Spora Hijau',
          'description':
              'Gunakan sendok makan bersih steril alkohol 70%. Kerik hingga batas miselium putih yang masih segar.',
        },
        {
          'title': 'Oles Larutan Kapur Tohor (CaCO3)',
          'description':
              'Oleskan pasta kapur tohor pekat atau fungisida nabati rebusan daun sirih ke bekas kerokan.',
        },
      ],
    },
    'healthy': {
      'name': 'Baglog Sehat Produktif',
      'scientific_name': 'Pleurotus ostreatus',
      'severity': 'healthy',
      'location_hint': 'Seluruh Baglog',
      'description':
          'Baglog dalam kondisi optimal, miselium putih merambat tebal tanpa tanda kontaminasi penyakit.',
      'steps': [
        {
          'title': 'Jaga Kelembapan Optimal',
          'description':
              'Pertahankan kelembapan relatif 80-90% dengan penyemprotan kabut halus 2-3 kali sehari.',
        },
        {
          'title': 'Pastikan Sirkulasi Udara Lancar',
          'description':
              'Buka ventilasi kumbung secara berkala agar sirkulasi oksigen optimal untuk pembentukan pinhead.',
        },
      ],
    },
  };

  static const Map<String, List<String>> _labelAliases = {
    'blackmold': ['blackmold', 'black_mold', 'black_bread_mold'],
    'greenmold': ['greenmold', 'green_mold'],
    'healthy': ['healthy', 'Healthy'],
  };

  /// Inisialisasi dan cache aset model TFLite serta metadata penyakit lokal.
  static Future<void> init() async {
    if (_cachedDiseases == null) {
      try {
        final diseasesString = await rootBundle.loadString(diseasesAssetPath);
        _cachedDiseases = jsonDecode(diseasesString) as List<dynamic>;
      } catch (_) {
        _cachedDiseases = [];
      }
    }

    if (!kIsWeb && _cachedModelBytes == null) {
      final rawModel = await rootBundle.load(kUnifiedModelAssetPath);
      _cachedModelBytes = rawModel.buffer.asUint8List(
        rawModel.offsetInBytes,
        rawModel.lengthInBytes,
      );
    }
  }

  /// Menjalankan inferensi TFLite on-device pada background isolate (`Isolate.run`)
  /// dan menerapkan Dual-Gate sebelum membentuk [ScanResult].
  /// Pada Flutter Web, langsung melempar [TfliteRuntimeUnavailableException]
  /// agar [ScanScreen] melakukan fallback ke endpoint backend `/api/v1/scans/predict`.
  static Future<ScanResult> classify({
    required Uint8List? imageBytes,
    required String rack,
    required int column,
  }) async {
    if (imageBytes == null || imageBytes.isEmpty) {
      throw const FormatException('Gambar kosong atau tidak ditemukan.');
    }
    if (kIsWeb) {
      throw const TfliteRuntimeUnavailableException(
        'On-device TFLite tidak tersedia di browser.',
      );
    }

    await init();
    final modelBytes = _cachedModelBytes!;

    final runResult =
        await runner.runUnifiedTfliteModel(modelBytes, imageBytes);
    final evaluation = evaluateBaglogDualGate(
      runResult.rawOutput,
      colorOk: runResult.colorOk,
      grainOk: runResult.grainOk,
      grainScore: runResult.grainScore,
      rejectionReason: runResult.rejectionReason,
    );
    return buildScanResultFromEvaluation(
      evaluation: evaluation,
      rack: rack,
      column: column,
    );
  }

  /// Memetakan [BaglogGateEvaluation] menjadi [ScanResult] untuk ditampilkan di UI.
  static ScanResult buildScanResultFromEvaluation({
    required BaglogGateEvaluation evaluation,
    required String rack,
    required int column,
  }) {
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

    if (!evaluation.isBaglog) {
      return ScanResult(
        id: scanId,
        diagnosisName: 'Bukan Baglog Jamur Tiram',
        scientificName: '',
        confidence: evaluation.baglogConfidence,
        infectionLocation: 'Objek Non-Baglog',
        severity: ScanSeverity.treatable,
        steps: const [
          ScanStep(
            title: 'Arahkan Kamera ke 1 Baglog',
            description:
                'Posisikan kamera pada jarak 15–30 cm tepat menghadap permukaan atau mulut baglog jamur tiram.',
          ),
          ScanStep(
            title: 'Pastikan Pencahayaan Cukup',
            description:
                'Gunakan lampu kilat (flash) bila kondisi dalam kumbung terlalu gelap lalu ulangi pemindaian.',
          ),
        ],
        rack: formattedRack,
        column: column,
        scannedAt: scannedAtStr,
        mlLabel: 'non_baglog',
        modelVersion: kUnifiedModelVersion,
        probabilities: evaluation.probabilities,
        description: evaluation.status,
        isBaglog: false,
        isValidDiagnosis: false,
        baglogConfidence: evaluation.baglogConfidence,
      );
    }

    if (!evaluation.isValidDiagnosis) {
      return ScanResult(
        id: scanId,
        diagnosisName: 'Tidak Yakin / Perlu Cek Manual',
        scientificName: '',
        confidence: evaluation.maxConfidence,
        infectionLocation: '',
        severity: ScanSeverity.treatable,
        steps: const [
          ScanStep(
            title: 'Foto Ulang Lebih Jelas',
            description:
                'Dekatkan kamera ke area cincin atau bercak yang dicurigai dan aktifkan flash agar tekstur spora terlihat tajam.',
          ),
          ScanStep(
            title: 'Lakukan Inspeksi Manual',
            description:
                'Periksa bau, warna miselium, dan kelembapan baglog secara langsung sebelum menentukan tindakan.',
          ),
        ],
        rack: formattedRack,
        column: column,
        scannedAt: scannedAtStr,
        mlLabel: evaluation.label,
        modelVersion: kUnifiedModelVersion,
        probabilities: evaluation.probabilities,
        description:
            'Keyakinan model berada di bawah ambang batas aman. Periksa kondisi baglog secara manual atau ulangi pemindaian dengan pencahayaan lebih baik.',
        isBaglog: true,
        isValidDiagnosis: false,
        baglogConfidence: evaluation.baglogConfidence,
      );
    }

    final diseaseData = _findDisease(evaluation.label) ??
        _builtinFallbackMetadata[evaluation.label];
    final severityStr =
        ((diseaseData?['severity'] as String?) ?? 'treatable').toLowerCase();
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

    return ScanResult(
      id: scanId,
      diagnosisName: diseaseData?['name']?.toString() ?? evaluation.label,
      scientificName: diseaseData?['scientific_name']?.toString() ?? '',
      confidence: evaluation.maxConfidence,
      infectionLocation: '',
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
      mlLabel: evaluation.label,
      modelVersion: kUnifiedModelVersion,
      probabilities: evaluation.probabilities,
      description: diseaseData?['description']?.toString(),
      isBaglog: true,
      isValidDiagnosis: true,
      baglogConfidence: evaluation.baglogConfidence,
    );
  }

  static Map<String, dynamic>? _findDisease(String mlLabel) {
    final diseases = _cachedDiseases;
    if (diseases == null) return null;
    final candidates = _labelAliases[mlLabel.toLowerCase()] ?? [mlLabel];
    for (final candidate in candidates) {
      final target = candidate.trim().toLowerCase();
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
    }
    return null;
  }

  /// Helper khusus unit test untuk menyuntikkan metadata penyakit tiruan.
  @visibleForTesting
  static void setTestingDiseases(List<dynamic>? diseases) {
    _cachedDiseases = diseases;
  }
}
