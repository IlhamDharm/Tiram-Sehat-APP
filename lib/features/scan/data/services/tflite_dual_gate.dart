import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// Dilempar ketika runtime native TFLite (`tflite_flutter` FFI) tidak tersedia
/// pada platform host (misalnya Flutter Web/Chrome atau test environment).
class TfliteRuntimeUnavailableException implements Exception {
  final String message;

  const TfliteRuntimeUnavailableException(this.message);

  @override
  String toString() => 'TfliteRuntimeUnavailableException: $message';
}

/// Hasil pra-pemrosesan citra `416x416` RGB beserta hasil Physical Surface Guard.
class PreprocessedUnifiedInput {
  final Float32List tensor;
  final bool colorOk;
  final bool grainOk;
  final double grainScore;
  final String? rejectionReason;

  const PreprocessedUnifiedInput({
    required this.tensor,
    required this.colorOk,
    this.grainOk = true,
    this.grainScore = 0.0,
    this.rejectionReason,
  });
}

/// Output mentah dari runner native TFLite beserta flag Physical Surface Guard.
class UnifiedModelRunResult {
  final List<double> rawOutput;
  final bool colorOk;
  final bool grainOk;
  final double? grainScore;
  final String? rejectionReason;

  const UnifiedModelRunResult({
    required this.rawOutput,
    required this.colorOk,
    this.grainOk = true,
    this.grainScore,
    this.rejectionReason,
  });
}

/// Hasil evaluasi 4 lapis (Color Guard + Neon-Green Guard + Grain Guard + Unified/Diagnosis Gate)
/// dari output tensor `[1, 4]` model TFLite v8.8.1.
class BaglogGateEvaluation {
  final bool colorOk;
  final bool grainOk;
  final double? grainScore;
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
    required this.colorOk,
    this.grainOk = true,
    this.grainScore,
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
const String kUnifiedModelVersion = 'unified-yolo-mobilenetv2-v8.8.1';
const int kUnifiedInputSize = 416;

// Lapis 1: Physical Surface Guard (Saturation-Aware Color + Neon-Green + Grain)
const double kMaxAlienColorRatio = 0.15;
const double kMaxNeonGreenRatio = 0.06;
const double kMinGrainScore = 2.60;

// Lapis 2: Unified Gate v8.8.1 (Fusi Bentuk YOLO + Auxiliary Texture Head)
const double kGateMainBaglogMinConf = 0.22;
const double kGateCloseUpMinBaglogConf = 0.14;
const double kGateCloseUpMoldTop1Min = 0.65;
const double kGateCloseUpMoldMarginMin = 0.35;
const double kGateCloseUpMoldSumMin = 0.80;
const double kGateCloseUpMoldSumMarginMin = 0.25;
const double kGateCloseUpHealthyTop1Min = 0.82;
const double kGateCloseUpHealthyMarginMin = 0.60;

// Lapis 3: Diagnosis Confidence Gate (termasuk Opsi A dominasi jamur)
const double kGateDiagMaxConfMin = 0.48;
const double kGateDiagMarginMin = 0.25;
const double kGateDiagMoldConfMin = 0.50;
const double kGateDiagMoldSumConfMin = 0.60;
const double kGateDiagMoldConfMarginMin = 0.14;
const double kGateDiagMoldSumMin = 0.65;
const double kGateDiagMoldSumMarginMin = 0.20;
const double kGateDiagMoldDomSumMin = 0.72;
const double kGateDiagMoldDomVsHealthyMin = 0.45;
const double kGateDiagMoldDomMarginMin = 0.10;

class _ColorGuardRatios {
  final double alienRatio;
  final double neonGreenRatio;

  const _ColorGuardRatios({
    required this.alienRatio,
    required this.neonGreenRatio,
  });
}

img.Image _ensureRgbUint8(img.Image image) {
  return image.format == img.Format.uint8 && image.numChannels == 3
      ? image
      : image.convert(format: img.Format.uint8, numChannels: 3);
}

_ColorGuardRatios _computeColorGuardRatios(img.Image sq416) {
  final rgb = _ensureRgbUint8(sq416);
  if (rgb.width < 4 || rgb.height < 4) {
    return const _ColorGuardRatios(alienRatio: 0.0, neonGreenRatio: 0.0);
  }

  final startY = rgb.height ~/ 4;
  final endY = (3 * rgb.height) ~/ 4;
  final startX = rgb.width ~/ 4;
  final endX = (3 * rgb.width) ~/ 4;

  var total = 0;
  var alienPixels = 0;
  var neonGreenPixels = 0;

  for (var y = startY; y < endY; y++) {
    for (var x = startX; x < endX; x++) {
      final p = rgb.getPixel(x, y);
      final r = p.r.toDouble();
      final g = p.g.toDouble();
      final b = p.b.toDouble();

      final cmax = math.max(r, math.max(g, b));
      final cmin = math.min(r, math.min(g, b));
      final sat = cmax > 0.0 ? (cmax - cmin) / cmax : 0.0;

      final isBlueCyan = (b - r > 30.0) && (b - g > 15.0) && (sat >= 0.35);
      final isBrightRedPink =
          (r > 150.0) && (r - g > 55.0) && (b > 70.0) && (sat >= 0.35);
      final isVividRedOrange =
          (r > 170.0) && (r - g > 80.0) && (r - b > 95.0) && (sat >= 0.50);
      final isNeonGreen =
          (g > 150.0) && (g - r > 55.0) && (g - b > 55.0) && (sat >= 0.65);

      if (isNeonGreen) neonGreenPixels++;
      if (isBlueCyan || isBrightRedPink || isVividRedOrange || isNeonGreen) {
        alienPixels++;
      }
      total++;
    }
  }

  if (total == 0) {
    return const _ColorGuardRatios(alienRatio: 0.0, neonGreenRatio: 0.0);
  }
  return _ColorGuardRatios(
    alienRatio: alienPixels / total,
    neonGreenRatio: neonGreenPixels / total,
  );
}

/// Lapis 1A — Saturation-Aware Color & Neon-Green Guard pada area tengah 50%.
/// Menolak jika proporsi warna asing > 15% atau hijau neon plastik > 6%.
bool isPlausibleBaglogColor(img.Image sq416) {
  final ratios = _computeColorGuardRatios(sq416);
  return ratios.alienRatio <= kMaxAlienColorRatio &&
      ratios.neonGreenRatio <= kMaxNeonGreenRatio;
}

/// Lapis 1B — Micro-Texture Grain Guard: menghitung rata-rata gradien luminans
/// orde-1 pada area tengah 50% untuk membedakan serbuk kayu vs permukaan halus/polos.
double computeMicroTextureGrain(img.Image sq416) {
  final rgb = _ensureRgbUint8(sq416);
  if (rgb.width < 4 || rgb.height < 4) return 0.0;

  final startY = rgb.height ~/ 4;
  final endY = (3 * rgb.height) ~/ 4;
  final startX = rgb.width ~/ 4;
  final endX = (3 * rgb.width) ~/ 4;
  final roiW = endX - startX;
  final roiH = endY - startY;
  if (roiW < 2 || roiH < 2) return 0.0;

  final gray = Float64List(roiH * roiW);
  for (var dy = 0; dy < roiH; dy++) {
    final rowOffset = dy * roiW;
    final y = startY + dy;
    for (var dx = 0; dx < roiW; dx++) {
      final p = rgb.getPixel(startX + dx, y);
      gray[rowOffset + dx] = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
    }
  }

  var gxSum = 0.0;
  var gxCount = 0;
  for (var dy = 0; dy < roiH; dy++) {
    final rowOffset = dy * roiW;
    for (var dx = 0; dx < roiW - 1; dx++) {
      gxSum += (gray[rowOffset + dx + 1] - gray[rowOffset + dx]).abs();
      gxCount++;
    }
  }

  var gySum = 0.0;
  var gyCount = 0;
  for (var dy = 0; dy < roiH - 1; dy++) {
    final rowOffset = dy * roiW;
    final nextRowOffset = (dy + 1) * roiW;
    for (var dx = 0; dx < roiW; dx++) {
      gySum += (gray[nextRowOffset + dx] - gray[rowOffset + dx]).abs();
      gyCount++;
    }
  }

  final gx = gxCount > 0 ? gxSum / gxCount : 0.0;
  final gy = gyCount > 0 ? gySum / gyCount : 0.0;
  return 0.5 * (gx + gy);
}

/// Mengembalikan true jika mikro-tekstur area tengah memenuhi ambang baglog (`>= 2.60`).
bool hasPlausibleBaglogGrain(img.Image sq416) {
  return computeMicroTextureGrain(sq416) >= kMinGrainScore;
}

String? _buildPhysicalRejectionReason(
  double alienRatio,
  double neonGreenRatio,
  double grainScore,
) {
  if (neonGreenRatio > kMaxNeonGreenRatio) {
    return 'Warna hijau neon/plastik terdeteksi '
        '(${(neonGreenRatio * 100).toStringAsFixed(1)}%)';
  }
  if (alienRatio > kMaxAlienColorRatio) {
    return 'Warna dominan tidak sesuai karakter baglog '
        '(${(alienRatio * 100).toStringAsFixed(1)}%)';
  }
  if (grainScore < kMinGrainScore) {
    return 'Permukaan terlalu halus/polos tanpa tekstur serbuk kayu '
        '(grain ${grainScore.toStringAsFixed(2)} < '
        '${kMinGrainScore.toStringAsFixed(1)})';
  }
  return null;
}

/// Melakukan decode, perbaikan orientasi EXIF (`bakeOrientation`),
/// center square crop, resize ke `416x416` RGB rentang `[0.0 .. 255.0]`,
/// sekaligus mengevaluasi Color Guard & Grain Guard dalam satu kali decode citra.
PreprocessedUnifiedInput prepareUnifiedModelInput(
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

  final rgbImage = _ensureRgbUint8(resized);
  final ratios = _computeColorGuardRatios(rgbImage);
  final colorOk = ratios.alienRatio <= kMaxAlienColorRatio &&
      ratios.neonGreenRatio <= kMaxNeonGreenRatio;
  final grainScore = computeMicroTextureGrain(rgbImage);
  final grainOk = grainScore >= kMinGrainScore;
  final rejectionReason = _buildPhysicalRejectionReason(
    ratios.alienRatio,
    ratios.neonGreenRatio,
    grainScore,
  );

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

  return PreprocessedUnifiedInput(
    tensor: input,
    colorOk: colorOk,
    grainOk: grainOk,
    grainScore: grainScore,
    rejectionReason: rejectionReason,
  );
}

/// Helper konversi citra ke `Float32List` `[1, 416, 416, 3]` rentang `[0.0 .. 255.0]`.
Float32List preprocessImageForUnifiedModel(
  Uint8List imageBytes, {
  int inputSize = kUnifiedInputSize,
}) {
  return prepareUnifiedModelInput(imageBytes, inputSize: inputSize).tensor;
}

/// Mengevaluasi 4 lapis penyaring v8.8.1 dari output `[1, 4]` model:
/// 1. Physical Surface Guard (`colorOk` + `grainOk`)
/// 2. Asymmetric Unified Gate (`passMain || passCloseUp`)
/// 3. Diagnosis Confidence Gate (`isValidDiagnosa`, termasuk Opsi A)
BaglogGateEvaluation evaluateBaglogDualGate(
  List<double> rawOutput, {
  bool colorOk = true,
  bool grainOk = true,
  double? grainScore,
  String? rejectionReason,
}) {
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

  var bestIdx = 0;
  for (var i = 1; i < 3; i++) {
    if (probs[i] > probs[bestIdx]) bestIdx = i;
  }

  final sorted = [...probs]..sort((a, b) => b.compareTo(a));
  final top1 = sorted[0];
  final margin = sorted[0] - sorted[1];
  final totalMold = probs[0] + probs[1];

  final passMain = baglogConf >= kGateMainBaglogMinConf;
  final passCloseUp = (baglogConf >= kGateCloseUpMinBaglogConf) &&
      ((bestIdx != 2 &&
              top1 >= kGateCloseUpMoldTop1Min &&
              margin >= kGateCloseUpMoldMarginMin) ||
          (bestIdx != 2 &&
              totalMold >= kGateCloseUpMoldSumMin &&
              margin >= kGateCloseUpMoldSumMarginMin) ||
          (bestIdx == 2 &&
              top1 >= kGateCloseUpHealthyTop1Min &&
              margin >= kGateCloseUpHealthyMarginMin));

  final surfaceOk = colorOk && grainOk;
  final isBaglog = surfaceOk && (passMain || passCloseUp);

  final maxConf = probs[bestIdx];
  final isValidDiagnosa = isBaglog &&
      ((maxConf >= kGateDiagMaxConfMin && margin >= kGateDiagMarginMin) ||
          (bestIdx != 2 &&
              maxConf >= kGateDiagMoldConfMin &&
              totalMold >= kGateDiagMoldSumConfMin &&
              margin >= kGateDiagMoldConfMarginMin) ||
          (bestIdx != 2 &&
              totalMold >= kGateDiagMoldSumMin &&
              margin >= kGateDiagMoldSumMarginMin) ||
          (bestIdx != 2 &&
              totalMold >= kGateDiagMoldDomSumMin &&
              (totalMold - probs[2]) >= kGateDiagMoldDomVsHealthyMin &&
              margin >= kGateDiagMoldDomMarginMin));

  late final String status;
  if (!isBaglog) {
    if (rejectionReason != null && rejectionReason.isNotEmpty) {
      status = 'Bukan Baglog — $rejectionReason';
    } else if (!colorOk) {
      status = 'Bukan Baglog — Warna dominan bukan karakter baglog jamur tiram';
    } else if (!grainOk) {
      status =
          'Bukan Baglog — Permukaan terlalu halus/polos tanpa tekstur serbuk kayu';
    } else {
      status = 'Bukan Baglog — Arahkan kamera ke baglog jamur tiram';
    }
  } else {
    status = isValidDiagnosa
        ? kUnifiedTfliteLabels[bestIdx]
        : 'Tidak Yakin / Perlu Cek Manual';
  }

  return BaglogGateEvaluation(
    colorOk: colorOk,
    grainOk: grainOk,
    grainScore: grainScore,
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
