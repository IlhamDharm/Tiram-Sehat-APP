import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'tflite_runner_stub.dart'
    if (dart.library.ffi) 'tflite_runner_io.dart' as impl;

/// Abstraksi runner TFLite lintas platform (native FFI di perangkat mobile/desktop,
/// stub pada Web).
abstract class TfliteRunner {
  /// Menjalankan inferensi pada bytes gambar mentah (JPEG/PNG/WebP) dan
  /// mengembalikan vektor probabilitas kelas `[0.0..1.0]`.
  Future<List<double>> run(Uint8List imageBytes);

  /// Menutup interpreter dan membebaskan memori native.
  Future<void> close();
}

/// Membuat instance [TfliteRunner] sesuai platform aktif.
///
/// Melempar [UnsupportedError] pada platform tanpa runtime TFLite native
/// (misalnya Flutter Web atau desktop tanpa library TFLite terpasang).
Future<TfliteRunner> createTfliteRunner({
  required Uint8List modelBytes,
  int threads = 4,
}) {
  return impl.createPlatformTfliteRunner(
    modelBytes: modelBytes,
    threads: threads,
  );
}

/// Mendekode bytes gambar (JPEG/PNG/WebP), menerapkan orientasi EXIF, mengubah
/// ukuran secara bilinear ke `(width, height)`, lalu mengembalikan buffer RGB
/// 3-channel uint8 datar (`[R, G, B, ...]`) berpanjang `width * height * 3`.
///
/// Format ini identik dengan pipeline Python di `backend/app/core/tflite_model.py`.
Uint8List preprocessImageToRgbBytes(
  Uint8List imageBytes, {
  required int width,
  required int height,
}) {
  final decoded = img.decodeImage(imageBytes);
  if (decoded == null) {
    throw const FormatException('File gambar tidak valid atau rusak.');
  }

  final oriented = img.bakeOrientation(decoded);
  final resized = img.copyResize(
    oriented,
    width: width,
    height: height,
    interpolation: img.Interpolation.linear,
  );
  final rgb = resized.convert(
    format: img.Format.uint8,
    numChannels: 3,
    noAnimation: true,
  );

  return rgb.getBytes(order: img.ChannelOrder.rgb);
}

/// Mengonversi buffer RGB uint8 `[0..255]` menjadi tensor `Float32List` `[0.0..255.0]`.
///
/// Model end-to-end v8 melakukan rescaling internal (`1/255` untuk YOLO ROI
/// detector dan `1/127.5 - 1` untuk MobileNetV2), sehingga nilai piksel harus
/// tetap dalam rentang `[0.0..255.0]`.
Float32List rgbBytesToFloat32Input(Uint8List rgbBytes) {
  final buffer = Float32List(rgbBytes.length);
  for (var i = 0; i < rgbBytes.length; i++) {
    buffer[i] = rgbBytes[i].toDouble();
  }
  return buffer;
}

/// Menormalisasi keluaran model menjadi distribusi probabilitas `[0.0..1.0]`.
///
/// Jika output masih berupa logit mentah (ada nilai negatif atau total > 1.5),
/// fungsi ini menerapkan softmax numerik stabil.
List<double> normalizeProbabilities(List<double> raw) {
  if (raw.isEmpty) return const [];

  var hasNegative = false;
  var sum = 0.0;
  for (final v in raw) {
    if (v < 0.0) hasNegative = true;
    sum += v;
  }

  if (hasNegative || sum > 1.5 || sum <= 0.0) {
    final maxVal = raw.reduce(math.max);
    final exps = List<double>.filled(raw.length, 0.0);
    var expSum = 0.0;
    for (var i = 0; i < raw.length; i++) {
      final e = math.exp(raw[i] - maxVal);
      exps[i] = e;
      expSum += e;
    }
    if (expSum <= 0.0) {
      return List<double>.filled(raw.length, 1.0 / raw.length);
    }
    return [for (final e in exps) (e / expSum).clamp(0.0, 1.0)];
  }

  return [for (final v in raw) v.clamp(0.0, 1.0)];
}
