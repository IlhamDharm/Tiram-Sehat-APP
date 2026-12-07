import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

/// Error inferensi yang pesannya aman ditampilkan ke pengguna.
class ClassifierException implements Exception {
  final String message;

  const ClassifierException(this.message);

  @override
  String toString() => message;
}

/// Keluaran mentah model: kelas dengan probabilitas tertinggi.
class RawPrediction {
  final String label;
  final double confidence;

  /// Probabilitas seluruh kelas setelah normalisasi (softmax bila perlu).
  final List<double> probabilities;

  const RawPrediction({
    required this.label,
    required this.confidence,
    required this.probabilities,
  });
}

/// Klasifikasi penyakit baglog secara on-device memakai `model.tflite`.
///
/// Urutan kelas dibaca dari `assets/models/labels.json` dan parameter
/// pra-proses dari `assets/models/preprocess.json` — keduanya juga dipakai
/// `ml-service`, sehingga aplikasi dan server memakai aturan yang sama.
class TfliteClassifier {
  TfliteClassifier._();

  static final TfliteClassifier instance = TfliteClassifier._();

  static const String modelAsset = 'assets/models/model.tflite';
  static const String labelsAsset = 'assets/models/labels.json';
  static const String preprocessAsset = 'assets/models/preprocess.json';

  /// Versi model yang dimuat, dicatat di log untuk melacak hasil scan.
  static const String modelVersion = 'mobilenetv2-3cls-v1';

  Interpreter? _interpreter;
  IsolateInterpreter? _isolateInterpreter;
  List<String> _labels = const <String>[];
  int _inputWidth = 224;
  int _inputHeight = 224;
  double _scale = 1.0;
  List<double> _mean = const <double>[0, 0, 0];
  bool _inputIsUint8 = false;
  bool _outputIsFloat = true;
  int _classCount = 0;

  bool get isLoaded => _isolateInterpreter != null && _labels.isNotEmpty;

  /// Memuat model sekali lalu menyimpannya sampai [dispose] dipanggil.
  Future<void> load() async {
    if (isLoaded) return;

    final labels = await _loadLabels();
    final preprocess = await _loadPreprocess();

    final Interpreter interpreter;
    try {
      interpreter = await Interpreter.fromAsset(
        modelAsset,
        options: InterpreterOptions()..threads = 2,
      );
    } catch (e) {
      throw ClassifierException('Model deteksi gagal dimuat ($e).');
    }

    try {
      final input = interpreter.getInputTensor(0);
      final output = interpreter.getOutputTensor(0);

      if (input.shape.length != 4 || input.shape[0] != 1) {
        throw ClassifierException(
          'Bentuk input model tidak sesuai: ${input.shape}.',
        );
      }
      if (input.shape[3] != 3) {
        throw ClassifierException(
          'Model meminta ${input.shape[3]} kanal, bukan RGB.',
        );
      }
      if (output.shape.length != 2 || output.shape[0] != 1) {
        throw ClassifierException(
          'Bentuk output model tidak sesuai: ${output.shape}.',
        );
      }

      final classCount = output.shape[1];
      if (classCount != labels.length) {
        throw ClassifierException(
          'Jumlah kelas model ($classCount) tidak sama dengan '
          'labels.json (${labels.length}).',
        );
      }

      if (input.type != TensorType.float32 && input.type != TensorType.uint8) {
        throw ClassifierException(
          'Tipe tensor input ${input.type} belum didukung.',
        );
      }
      if (output.type != TensorType.float32 &&
          output.type != TensorType.uint8 &&
          output.type != TensorType.int8) {
        throw ClassifierException(
          'Tipe tensor output ${output.type} belum didukung.',
        );
      }

      final isolateInterpreter = await IsolateInterpreter.create(
        address: interpreter.address,
      );

      _interpreter = interpreter;
      _isolateInterpreter = isolateInterpreter;
      _labels = labels;
      _inputWidth = input.shape[2];
      _inputHeight = input.shape[1];
      _scale = (preprocess['scale'] as num?)?.toDouble() ?? 1.0;
      _mean = List<double>.from(
        (preprocess['mean'] as List<dynamic>? ?? const <dynamic>[0, 0, 0])
            .map((value) => (value as num).toDouble()),
      );
      _inputIsUint8 = input.type == TensorType.uint8;
      _outputIsFloat = output.type == TensorType.float32;
      _classCount = classCount;
    } catch (e) {
      interpreter.close();
      if (e is ClassifierException) rethrow;
      throw ClassifierException('Model deteksi tidak valid ($e).');
    }
  }

  /// Menjalankan inferensi pada foto baglog.
  ///
  /// Melempar [ClassifierException] bila foto tidak terbaca atau model belum
  /// siap; tidak pernah mengembalikan hasil tebakan.
  Future<RawPrediction> predict(Uint8List? imageBytes) async {
    if (imageBytes == null || imageBytes.isEmpty) {
      throw const ClassifierException(
        'Foto kosong. Silakan ambil gambar ulang.',
      );
    }

    await load();

    final isolate = _isolateInterpreter;
    if (isolate == null) {
      throw const ClassifierException('Model deteksi belum siap.');
    }

    // Pra-proses di isolate terpisah agar UI tidak tersendat.
    final width = _inputWidth;
    final height = _inputHeight;
    final scale = _scale;
    final mean = _mean;
    final asUint8 = _inputIsUint8;
    final bytes = imageBytes;

    final Uint8List inputBytes;
    try {
      inputBytes = await Isolate.run(
        () => _preprocessToTensor(
          bytes,
          width: width,
          height: height,
          scale: scale,
          mean: mean,
          asUint8: asUint8,
        ),
      );
    } on ClassifierException {
      rethrow;
    } catch (e) {
      throw ClassifierException('Foto tidak dapat diproses ($e).');
    }

    late final List<double> probabilities;
    if (_outputIsFloat) {
      final output = <List<double>>[
        List<double>.filled(_classCount, 0.0),
      ];
      await isolate.run(inputBytes, output);
      probabilities = normalize(output[0]);
    } else {
      final output = <List<int>>[List<int>.filled(_classCount, 0)];
      await isolate.run(inputBytes, output);
      final params = _interpreter!.getOutputTensor(0).params;
      probabilities = normalize(
        output[0].map((v) => (v - params.zeroPoint) * params.scale).toList(),
      );
    }

    var bestIndex = 0;
    for (var i = 1; i < probabilities.length; i++) {
      if (probabilities[i] > probabilities[bestIndex]) bestIndex = i;
    }

    return RawPrediction(
      label: _labels[bestIndex],
      confidence: probabilities[bestIndex].clamp(0.0, 1.0),
      probabilities: probabilities,
    );
  }

  /// Menghapus interpreter dan isolate yang dipegang aplikasi.
  Future<void> dispose() async {
    await _isolateInterpreter?.close();
    _interpreter?.close();
    _isolateInterpreter = null;
    _interpreter = null;
    _labels = const <String>[];
    _classCount = 0;
  }

  /// Mengubah logits menjadi probabilitas. Model yang sudah mengeluarkan
  /// probabilitas (jumlah mendekati 1, semua nilai positif) dilewat apa adanya.
  static List<double> normalize(List<double> values) {
    var sum = 0.0;
    var minimum = double.infinity;
    for (final value in values) {
      sum += value;
      if (value < minimum) minimum = value;
    }
    if (sum <= 1.5 && minimum >= 0.0) return values;

    var maximum = double.negativeInfinity;
    for (final value in values) {
      if (value > maximum) maximum = value;
    }

    final exponentials = <double>[];
    var exponentialSum = 0.0;
    for (final value in values) {
      final exp = math.exp(value - maximum);
      exponentials.add(exp);
      exponentialSum += exp;
    }
    return exponentials.map((value) => value / exponentialSum).toList();
  }

  Future<List<String>> _loadLabels() async {
    try {
      final decoded = jsonDecode(await rootBundle.loadString(labelsAsset));
      if (decoded is! List || decoded.isEmpty) {
        throw const FormatException('labels.json harus berupa list berisi');
      }
      return decoded.map((value) => value.toString()).toList();
    } catch (e) {
      throw ClassifierException('labels.json tidak dapat dibaca ($e).');
    }
  }

  Future<Map<String, dynamic>> _loadPreprocess() async {
    try {
      final decoded =
          jsonDecode(await rootBundle.loadString(preprocessAsset));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('preprocess.json harus berupa object');
      }
      return decoded;
    } catch (e) {
      throw ClassifierException('preprocess.json tidak dapat dibaca ($e).');
    }
  }
}

/// Mengubah bytes foto menjadi tensor input model.
///
/// Urutan langkah disamakan dengan `ml-service`: baca EXIF -> RGB -> resize
/// bilinear ukuran model -> normalisasi `pixel * scale - mean`.
Uint8List _preprocessToTensor(
  Uint8List bytes, {
  required int width,
  required int height,
  required double scale,
  required List<double> mean,
  required bool asUint8,
}) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const ClassifierException(
      'Foto tidak terbaca. Silakan ambil gambar ulang.',
    );
  }

  final oriented = img.bakeOrientation(decoded);
  final resized = img.copyResize(
    oriented,
    width: width,
    height: height,
    interpolation: img.Interpolation.linear,
  );

  final channels = 3;
  if (asUint8) {
    final tensor = Uint8List(width * height * channels);
    var index = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final pixel = resized.getPixel(x, y);
        tensor[index++] = pixel.r.toInt();
        tensor[index++] = pixel.g.toInt();
        tensor[index++] = pixel.b.toInt();
      }
    }
    return tensor;
  }

  final tensor = Uint8List(width * height * channels * 4);
  final data = ByteData.view(tensor.buffer);
  var index = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final pixel = resized.getPixel(x, y);
      data.setFloat32(index * 4, pixel.r * scale - mean[0], Endian.little);
      index++;
      data.setFloat32(index * 4, pixel.g * scale - mean[1], Endian.little);
      index++;
      data.setFloat32(index * 4, pixel.b * scale - mean[2], Endian.little);
      index++;
    }
  }
  return tensor;
}
