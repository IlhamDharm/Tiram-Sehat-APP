import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import '../../domain/models/scan_result.dart';

/// Dilempar ketika runtime native TFLite (`tflite_flutter` FFI) tidak tersedia
/// pada platform host (misalnya desktop/web atau test environment).
class TfliteRuntimeUnavailableException implements Exception {
  final String message;

  const TfliteRuntimeUnavailableException(this.message);

  @override
  String toString() => 'TfliteRuntimeUnavailableException: $message';
}

/// Hasil evaluasi Dual-Gate dari output tensor `[1, 4]` model TFLite v8.
class BaglogGateEvaluation {
  final bool isBaglog;
  final bool isValidDiagnosis;
  final String status;
  final int bestIdx;
  final String label;
  final double maxConfidence;
  final double totalMold;
  final double baglogConfidence;
  final Map<String, double> probabilities;

  const BaglogGateEvaluation({
    required this.isBaglog,
    required this.isValidDiagnosis,
    required this.status,
    required this.bestIdx,
    required this.label,
    required this.maxConfidence,
    required this.totalMold,
    required this.baglogConfidence,
    required this.probabilities,
  });
}

/// Label kanonik sesuai urutan indeks output `[0, 1, 2]` model
/// `tiramsehat_unified_yolo_mobilenetv2.tflite`.
const List<String> kUnifiedTfliteLabels = ['blackmold', 'greenmold', 'healthy'];

const String kUnifiedModelAssetPath =
    'assets/models/tiramsehat_unified_yolo_mobilenetv2.tflite';
const String kUnifiedModelVersion = 'unified-yolo-mobilenetv2-v8';
const int kUnifiedInputSize = 416;

const double kGateBaglogMinConf = 0.30;
const double kGateCloseUpTop1Min = 0.68;
const double kGateCloseUpMarginMin = 0.35;
const double kGateDiagMaxConfMin = 0.48;
const double kGateDiagMoldSumMin = 0.58;

/// Melakukan decode, perbaikan orientasi EXIF (`bakeOrientation`),
/// center square crop, resize ke [inputSize]x[inputSize], dan konversi
/// ke buffer `Float32List` RGB dengan rentang asli `[0.0 .. 255.0]`.
Float32List preprocessImageForUnifiedModel(
  Uint8List imageBytes, {
  int inputSize = kUnifiedInputSize,
}) {
  final decoded = img.decodeImage(imageBytes);
  if (decoded == null) {
    throw const FormatException('Gagal membaca data gambar.');
  }

  final oriented = img.bakeOrientation(decoded);
  final squareSize =
      oriented.width < oriented.height ? oriented.width : oriented.height;
  final offsetX = (oriented.width - squareSize) ~/ 2;
  final offsetY = (oriented.height - squareSize) ~/ 2;

  final cropped = img.copyCrop(
    oriented,
    x: offsetX,
    y: offsetY,
    width: squareSize,
    height: squareSize,
  );

  final resized = img.copyResize(
    cropped,
    width: inputSize,
    height: inputSize,
    interpolation: img.Interpolation.linear,
  );

  final rgbImage = resized.format == img.Format.uint8 && resized.numChannels == 3
      ? resized
      : resized.convert(format: img.Format.uint8, numChannels: 3);

  final input = Float32List(1 * inputSize * inputSize * 3);
  var ptr = 0;
  for (var y = 0; y < inputSize; y++) {
    for (var x = 0; x < inputSize; x++) {
      final pixel = rgbImage.getPixel(x, y);
      input[ptr++] = pixel.r.toDouble();
      input[ptr++] = pixel.g.toDouble();
      input[ptr++] = pixel.b.toDouble();
    }
  }
  return input;
}

/// Mengevaluasi 2 gerbang validasi (*Dual-Gate*) dari output `[1, 4]` model v8:
/// - `rawOutput[0]` : Black Mold
/// - `rawOutput[1]` : Green Mold
/// - `rawOutput[2]` : Healthy
/// - `rawOutput[3]` : `baglog_conf` (YOLOv8n detector)
BaglogGateEvaluation evaluateBaglogDualGate(List<double> rawOutput) {
  if (rawOutput.length < 4) {
    throw ArgumentError(
      'Output model harus memiliki minimal 4 elemen [p0, p1, p2, baglog_conf], '
      'diterima ${rawOutput.length}.',
    );
  }

  final probs = <double>[
    rawOutput[0].clamp(0.0, 1.0).toDouble(),
    rawOutput[1].clamp(0.0, 1.0).toDouble(),
    rawOutput[2].clamp(0.0, 1.0).toDouble(),
  ];
  final baglogConf = rawOutput[3].clamp(0.0, 1.0).toDouble();

  final sorted = [...probs]..sort((a, b) => b.compareTo(a));
  final top1 = sorted[0];
  final margin = sorted[0] - sorted[1];

  final isBaglog = (baglogConf >= kGateBaglogMinConf) ||
      (top1 >= kGateCloseUpTop1Min && margin >= kGateCloseUpMarginMin);

  var bestIdx = 0;
  for (var i = 1; i < 3; i++) {
    if (probs[i] > probs[bestIdx]) bestIdx = i;
  }

  final maxConf = probs[bestIdx];
  final totalMold = probs[0] + probs[1];
  final isValidDiagnosa = isBaglog &&
      ((maxConf >= kGateDiagMaxConfMin) ||
          (bestIdx != 2 && totalMold >= kGateDiagMoldSumMin));

  final status = !isBaglog
      ? 'Bukan Baglog — Arahkan kamera ke baglog jamur tiram'
      : isValidDiagnosa
          ? kUnifiedTfliteLabels[bestIdx]
          : 'Tidak Yakin / Perlu Cek Manual';

  return BaglogGateEvaluation(
    isBaglog: isBaglog,
    isValidDiagnosis: isValidDiagnosa,
    status: status,
    bestIdx: bestIdx,
    label: kUnifiedTfliteLabels[bestIdx],
    maxConfidence: maxConf,
    totalMold: totalMold,
    baglogConfidence: baglogConf,
    probabilities: {
      'blackmold': probs[0],
      'greenmold': probs[1],
      'healthy': probs[2],
    },
  );
}

List<double> _executeUnifiedModelInIsolate(
  Uint8List modelBytes,
  Uint8List imageBytes,
) {
  final input = preprocessImageForUnifiedModel(imageBytes);

  late final Interpreter interpreter;
  try {
    interpreter = Interpreter.fromBuffer(modelBytes);
  } catch (e) {
    throw TfliteRuntimeUnavailableException(e.toString());
  }

  try {
    final output = List.generate(1, (_) => List.filled(4, 0.0));
    interpreter.run(
      input.reshape<double>([1, kUnifiedInputSize, kUnifiedInputSize, 3]),
      output,
    );
    return output[0].map((v) => (v as num).toDouble()).toList(growable: false);
  } finally {
    interpreter.close();
  }
}

class OnDeviceClassifierService {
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
        final diseasesString =
            await rootBundle.loadString('assets/models/diseases.json');
        _cachedDiseases = jsonDecode(diseasesString) as List<dynamic>;
      } catch (_) {
        _cachedDiseases = [];
      }
    }

    if (_cachedModelBytes == null) {
      final rawModel = await rootBundle.load(kUnifiedModelAssetPath);
      _cachedModelBytes = rawModel.buffer.asUint8List();
    }
  }

  /// Menjalankan inferensi TFLite on-device pada background isolate (`Isolate.run`)
  /// dan menerapkan Dual-Gate sebelum membentuk [ScanResult].
  static Future<ScanResult> classify({
    required Uint8List? imageBytes,
    required String rack,
    required int column,
  }) async {
    if (imageBytes == null || imageBytes.isEmpty) {
      throw const FormatException('Gambar kosong atau tidak ditemukan.');
    }

    await init();
    final modelBytes = _cachedModelBytes!;

    final rawOutput = await Isolate.run(
      () => _executeUnifiedModelInIsolate(modelBytes, imageBytes),
    );

    final evaluation = evaluateBaglogDualGate(rawOutput);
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
    final formattedRack =
        rack.startsWith('Rak') ? rack : 'Rak Kumbung ${rack.toUpperCase()}';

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
        infectionLocation: 'Permukaan Baglog',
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
    final severityStr = (diseaseData?['severity'] as String?) ?? 'treatable';
    final ScanSeverity severity = severityStr == 'healthy'
        ? ScanSeverity.healthy
        : severityStr == 'must_discard'
            ? ScanSeverity.mustDiscard
            : ScanSeverity.treatable;

    final rawSteps = (diseaseData?['steps'] as List<dynamic>?) ?? const [];
    final steps = rawSteps
        .map((s) => ScanStep(
              title: s['title'] as String? ?? '',
              description: s['description'] as String? ?? '',
            ))
        .toList();

    return ScanResult(
      id: scanId,
      diagnosisName: diseaseData?['name'] as String? ?? evaluation.label,
      scientificName: diseaseData?['scientific_name'] as String? ?? '',
      confidence: evaluation.maxConfidence,
      infectionLocation:
          diseaseData?['location_hint'] as String? ?? 'Permukaan Baglog',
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
      description: diseaseData?['description'] as String?,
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
      for (final item in diseases) {
        if (item is Map<String, dynamic> &&
            (item['ml_label']?.toString().toLowerCase() ==
                candidate.toLowerCase())) {
          return item;
        }
      }
    }
    return null;
  }
}
