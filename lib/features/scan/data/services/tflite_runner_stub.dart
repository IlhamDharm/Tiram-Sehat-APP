import 'dart:typed_data';
import 'tflite_dual_gate.dart';

/// Stub Web untuk inferensi TFLite on-device.
/// Pada platform Web/Chrome, inferensi otomatis dialihkan ke endpoint backend.
Future<UnifiedModelRunResult> runUnifiedTfliteModel(
  Uint8List modelBytes,
  Uint8List imageBytes,
) {
  throw const TfliteRuntimeUnavailableException(
    'On-device TFLite FFI tidak didukung pada Flutter Web.',
  );
}
