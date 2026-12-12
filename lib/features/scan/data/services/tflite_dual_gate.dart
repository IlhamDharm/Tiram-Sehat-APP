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

/// Hasil pra-pemrosesan citra `416x416` RGB beserta hasil Color Guard.
class PreprocessedUnifiedInput {
  final Float32List tensor;
  final bool colorOk;

  const PreprocessedUnifiedInput({
    required this.tensor,
    required this.colorOk,
  });
}

/// Output mentah dari runner native TFLite beserta flag Color Guard citra.
class UnifiedModelRunResult {
  final List<double> rawOutput;
  final bool colorOk;

  const UnifiedModelRunResult({
    required this.rawOutput,
    required this.colorOk,
  });
}

/// Hasil evaluasi 3 lapis (Color Guard + Asymmetric Dual-Gate + Diagnosis Gate)
/// dari output tensor `[1, 4]` model TFLite v8.
class BaglogGateEvaluation {
  final bool colorOk;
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

// Lapis 1: Color Guard pada area tengah 50% (104..312)
const int kColorGuardStart = 104;
const int kColorGuardEnd = 312;
const int kColorGuardStride = 4;
const double kMaxAlienColorRatio = 0.15;

// Lapis 2: Asymmetric Dual-Gate
const double kGateBaglogMinConf = 0.11;
const double kGateCloseUpMinBaglogConf = 0.02;
const double kGateBlackMoldCloseUpTop1Min = 0.78;
const double kGateBlackMoldCloseUpMarginMin = 0.65;
const double kGateOtherCloseUpTop1Min = 0.68;
const double kGateOtherCloseUpMarginMin = 0.38;
const double kGateBorderlineMoldSumMin = 0.85;

// Lapis 3: Diagnosis Confidence Gate
const double kGateDiagMaxConfMin = 0.48;
const double kGateDiagMoldSumMin = 0.58;

/// Lapis 1 — Color Guard: memeriksa area tengah 50% (`x: 104..312, y: 104..312`)
/// dari citra persegi `416x416` RGB. Menolak gambar jika proporsi piksel warna
/// asing (biru/cyan seperti e-KTP/layar, merah/pink/oranye mencolok, atau
/// kuning sintetis jenuh seperti kubus Rubik/plastik) > 15%.
bool isPlausibleBaglogColor(img.Image sq416) {
  final rgb = sq416.format == img.Format.uint8 && sq416.numChannels == 3
      ? sq416
      : sq416.convert(format: img.Format.uint8, numChannels: 3);

  var total = 0;
  var alienPixels = 0;
  final endY = rgb.height < kColorGuardEnd ? rgb.height : kColorGuardEnd;
  final endX = rgb.width < kColorGuardEnd ? rgb.width : kColorGuardEnd;

  for (var y = kColorGuardStart; y < endY; y += kColorGuardStride) {
    for (var x = kColorGuardStart; x < endX; x += kColorGuardStride) {
      final p = rgb.getPixel(x, y);
      final r = p.r.toInt();
      final g = p.g.toInt();
      final b = p.b.toInt();
      total++;

      final isBlueCyan = (b - r > 18) && (b - g > 10);
      final isBrightRedPink = (r > 150) && (r - g > 55) && (b > 70);
      final isVividRedOrange = (r > 165) && (r - g > 75) && (r - b > 90);
      final isVividYellow =
          (r > 145) && (g > 125) && (b < 85) && (r - b > 80) && (g - b > 65);
      if (isBlueCyan || isBrightRedPink || isVividRedOrange || isVividYellow) {
        alienPixels++;
      }
    }
  }

  if (total == 0) return true;
  return (alienPixels / total) <= kMaxAlienColorRatio;
}

/// Melakukan decode, perbaikan orientasi EXIF (`bakeOrientation`),
/// center square crop, resize ke `416x416` RGB rentang `[0.0 .. 255.0]`,
/// sekaligus mengevaluasi Color Guard dalam satu kali decode citra.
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

  final rgbImage = resized.format == img.Format.uint8 && resized.numChannels == 3
      ? resized
      : resized.convert(format: img.Format.uint8, numChannels: 3);

  final colorOk = isPlausibleBaglogColor(rgbImage);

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

  return PreprocessedUnifiedInput(tensor: input, colorOk: colorOk);
}

/// Helper konversi citra ke `Float32List` `[1, 416, 416, 3]` rentang `[0.0 .. 255.0]`.
Float32List preprocessImageForUnifiedModel(
  Uint8List imageBytes, {
  int inputSize = kUnifiedInputSize,
}) {
  return prepareUnifiedModelInput(imageBytes, inputSize: inputSize).tensor;
}

/// Mengevaluasi 3 lapis penyaring dari output `[1, 4]` model v8:
/// 1. Color Guard (`colorOk`)
/// 2. Asymmetric Dual-Gate (`passYoloGate || passCloseUpGate`)
/// 3. Diagnosis Confidence Gate (`isValidDiagnosa`)
BaglogGateEvaluation evaluateBaglogDualGate(
  List<double> rawOutput, {
  bool colorOk = true,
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

  final passYoloGate = baglogConf >= kGateBaglogMinConf;
  final passCloseUpGate = (bestIdx == 0)
      ? (baglogConf >= kGateCloseUpMinBaglogConf &&
          top1 >= kGateBlackMoldCloseUpTop1Min &&
          margin >= kGateBlackMoldCloseUpMarginMin)
      : (baglogConf >= kGateCloseUpMinBaglogConf &&
          top1 >= kGateOtherCloseUpTop1Min &&
          margin >= kGateOtherCloseUpMarginMin);

  final maxConf = probs[bestIdx];
  final totalMold = probs[0] + probs[1];
  final isConfidentBaglog = passYoloGate || passCloseUpGate;
  final isAmbiguousBorderline = !isConfidentBaglog &&
      bestIdx == 0 &&
      baglogConf >= kGateCloseUpMinBaglogConf &&
      totalMold >= kGateBorderlineMoldSumMin;

  final isBaglog = colorOk && (isConfidentBaglog || isAmbiguousBorderline);
  final isValidDiagnosa = colorOk &&
      isConfidentBaglog &&
      ((maxConf >= kGateDiagMaxConfMin) ||
          (bestIdx != 2 && totalMold >= kGateDiagMoldSumMin));

  final status = !isBaglog
      ? 'Bukan Baglog — Arahkan kamera ke baglog jamur tiram'
      : isValidDiagnosa
          ? kUnifiedTfliteLabels[bestIdx]
          : 'Tidak Yakin / Perlu Cek Manual';

  return BaglogGateEvaluation(
    colorOk: colorOk,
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
