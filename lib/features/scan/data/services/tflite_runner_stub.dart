import 'dart:typed_data';
import 'tflite_runner.dart';

Future<TfliteRunner> createPlatformTfliteRunner({
  required Uint8List modelBytes,
  int threads = 4,
}) async {
  throw UnsupportedError(
    'Inferensi TFLite on-device tidak didukung pada platform web.',
  );
}
