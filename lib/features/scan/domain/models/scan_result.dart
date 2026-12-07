import 'baglog_location.dart';

/// Model domain hasil pemindaian baglog.
///
/// Model ini sengaja tidak bergantung pada layer data/UI agar bisa dipakai
/// oleh service on-device, antrean offline, maupun widget hasil scan.
///
/// [unknown] berarti model menolak hasilnya (keyakinan rendah atau kelas
/// tidak dikenal). Status ini tidak boleh disimpan ke riwayat maupun backend.
enum ScanSeverity { treatable, mustDiscard, healthy, unknown }

class ScanStep {
  final String title;
  final String description;

  const ScanStep({required this.title, required this.description});
}

class ScanResult {
  final String id;
  final String diagnosisName;
  final String scientificName;
  final double confidence;
  final String infectionLocation;
  final ScanSeverity severity;
  final List<ScanStep> steps;
  final String rack;
  final int column;
  final BaglogLocation? location;
  final String scannedAt;
  final String? imageUrl;
  final String? mlLabel;
  final String? modelVersion;
  final Map<String, double> probabilities;
  final String? description;
  final bool isBaglog;
  final bool isValidDiagnosis;
  final double? baglogConfidence;

  const ScanResult({
    required this.id,
    required this.diagnosisName,
    required this.scientificName,
    required this.confidence,
    required this.infectionLocation,
    required this.severity,
    required this.steps,
    required this.rack,
    required this.column,
    this.location,
    required this.scannedAt,
    this.imageUrl,
    this.mlLabel,
    this.modelVersion,
    this.probabilities = const {},
    this.description,
    this.isBaglog = true,
    this.isValidDiagnosis = true,
    this.baglogConfidence,
  });

  /// Mengembalikan kode lokasi baglog (misal `1-2-A-4`) bila tersedia.
  String get locationCode {
    if (location != null && location!.isValid) return location!.code;
    final parsed = BaglogLocation.tryParseValid(rack);
    if (parsed != null) return parsed.code;
    return '$rack • Kolom $column';
  }

  ScanResult copyWith({
    String? rack,
    int? column,
    BaglogLocation? location,
    String? imageUrl,
    String? mlLabel,
    String? modelVersion,
    Map<String, double>? probabilities,
    String? description,
    bool? isBaglog,
    bool? isValidDiagnosis,
    double? baglogConfidence,
  }) {
    return ScanResult(
      id: id,
      diagnosisName: diagnosisName,
      scientificName: scientificName,
      confidence: confidence,
      infectionLocation: infectionLocation,
      severity: severity,
      steps: steps,
      rack: rack ?? this.rack,
      column: column ?? this.column,
      location: location ?? this.location,
      scannedAt: scannedAt,
      imageUrl: imageUrl ?? this.imageUrl,
      mlLabel: mlLabel ?? this.mlLabel,
      modelVersion: modelVersion ?? this.modelVersion,
      probabilities: probabilities ?? this.probabilities,
      description: description ?? this.description,
      isBaglog: isBaglog ?? this.isBaglog,
      isValidDiagnosis: isValidDiagnosis ?? this.isValidDiagnosis,
      baglogConfidence: baglogConfidence ?? this.baglogConfidence,
    );
  }
}
