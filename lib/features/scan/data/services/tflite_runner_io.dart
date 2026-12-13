import 'dart:isolate';
import 'dart:typed_data';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'tflite_dual_gate.dart';

UnifiedModelRunResult _executeUnifiedModelInIsolate(
  Uint8List modelBytes,
  Uint8List imageBytes,
) {
  final prepared = prepareUnifiedModelInput(imageBytes);

  late final Interpreter interpreter;
  try {
    interpreter = Interpreter.fromBuffer(modelBytes);
  } catch (e) {
    throw TfliteRuntimeUnavailableException(e.toString());
  }

  try {
    final output = List.generate(1, (_) => List.filled(4, 0.0));
    interpreter.run(
      prepared.tensor.reshape<double>(
        [1, kUnifiedInputSize, kUnifiedInputSize, 3],
      ),
      output,
    );
    final raw = output[0]
        .map((v) => (v as num).toDouble())
        .toList(growable: false);
    return UnifiedModelRunResult(
      rawOutput: raw,
      colorOk: prepared.colorOk,
      grainOk: prepared.grainOk,
      grainScore: prepared.grainScore,
      rejectionReason: prepared.rejectionReason,
    );
  } finally {
    interpreter.close();
  }
}

/// Menjalankan inferensi TFLite on-device di background isolate (`Isolate.run`).
Future<UnifiedModelRunResult> runUnifiedTfliteModel(
  Uint8List modelBytes,
  Uint8List imageBytes,
) {
  return Isolate.run(
    () => _executeUnifiedModelInIsolate(modelBytes, imageBytes),
  );
}
