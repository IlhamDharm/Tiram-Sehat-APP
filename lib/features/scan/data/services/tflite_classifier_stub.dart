import 'dart:typed_data';

import 'tflite_types.dart';

/// Stub klasifikasi TFLite untuk platform Web (yang tidak mendukung `dart:ffi`).
///
/// Pada Flutter Web, inferensi dilakukan lewat backend API (`ScanApiService`).
class TfliteClassifier {
  TfliteClassifier._();

  static final TfliteClassifier instance = TfliteClassifier._();

  static const String modelVersion = 'mobilenetv2-3cls-v1';

  bool get isLoaded => false;

  Future<void> load() async {
    throw const ClassifierException(
      'Model on-device TFLite tidak tersedia di browser.',
    );
  }

  Future<RawPrediction> predict(Uint8List? imageBytes) async {
    throw const ClassifierException(
      'Deteksi on-device tidak didukung di Web. Pastikan server backend aktif.',
    );
  }

  Future<void> dispose() async {}

  static List<double> normalize(List<double> values) =>
      normalizeLogits(values);
}
