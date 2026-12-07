import 'dart:math' as math;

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

/// Mengubah logits menjadi probabilitas. Model yang sudah mengeluarkan
/// probabilitas (jumlah mendekati 1, semua nilai positif) dilewat apa adanya.
List<double> normalizeLogits(List<double> values) {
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
