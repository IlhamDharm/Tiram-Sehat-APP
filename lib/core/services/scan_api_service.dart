import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../../features/history/domain/models/history_item.dart';
import '../../features/scan/domain/models/baglog_location.dart';
import '../../features/scan/domain/models/scan_result.dart';
import '../network/api_client.dart';
import '../network/api_providers.dart';

/// Layanan API terpadu untuk integrasi Cloudinary & Neon DB melalui backend
/// `/api/v1/uploads` dan `/api/v1/scans`.
class ScanApiService {
  ScanApiService._();
  static final ScanApiService instance = ScanApiService._();

  static String get defaultBaseUrl => kBackendBaseUrl;

  static MediaType _detectImageMediaType(Uint8List bytes, String filename) {
    final lower = filename.toLowerCase();
    final isPng =
        bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    if (isPng || lower.endsWith('.png')) {
      return MediaType('image', 'png');
    }
    if (lower.endsWith('.webp')) {
      return MediaType('image', 'webp');
    }
    return MediaType('image', 'jpeg');
  }

  /// Mengirim foto ke backend `POST /api/v1/scans/predict` untuk klasifikasi
  /// langsung dengan model TFLite tanpa menyimpan ke database terlebih dahulu.
  Future<ScanResult> predictImage({
    required Uint8List bytes,
    required ApiClient api,
    String filename = 'scan.jpg',
    String rack = 'Rak Kumbung',
    int column = 0,
  }) async {
    try {
      await api.get('/health');
    } catch (_) {
      // Tetap lanjut menggunakan activeBaseUrl / baseUrl.
    }

    http.MultipartRequest buildRequest() {
      final uri = Uri.parse('${api.activeBaseUrl}/api/v1/scans/predict');
      final request = http.MultipartRequest('POST', uri);
      if (api.hasToken && api.accessToken != null) {
        request.headers['Authorization'] = 'Bearer ${api.accessToken}';
      }
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename,
          contentType: _detectImageMediaType(bytes, filename),
        ),
      );
      return request;
    }

    var streamed = await api.sendMultipart(
      buildRequest(),
      timeout: const Duration(seconds: 30),
    );
    var response = await http.Response.fromStream(streamed);
    if (response.statusCode == 401 && api.hasToken) {
      if (await api.refreshAccessToken()) {
        streamed = await api.sendMultipart(
          buildRequest(),
          timeout: const Duration(seconds: 30),
        );
        response = await http.Response.fromStream(streamed);
      }
    }

    Map<String, dynamic> decoded = const {};
    try {
      final raw = jsonDecode(response.body);
      if (raw is Map<String, dynamic>) decoded = raw;
    } catch (_) {}

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final errObj = decoded['error'];
      final errMsg = errObj is Map
          ? errObj['message']?.toString()
          : decoded['detail']?.toString();
      throw Exception(
        errMsg ?? 'Gagal menganalisis gambar (HTTP ${response.statusCode})',
      );
    }

    final data = decoded['data'] as Map<String, dynamic>? ?? decoded;
    final parsedSteps = _parseSteps(data['steps'], withDefaultFallback: true);
    final rawConf = data['confidence'] ?? data['confidence_score'];
    final double confPercent = _normalizeConfidencePercent(rawConf);

    final severityStr = (data['severity']?.toString() ?? '').toLowerCase();
    final severity = severityStr == 'healthy'
        ? ScanSeverity.healthy
        : severityStr == 'must_discard'
        ? ScanSeverity.mustDiscard
        : ScanSeverity.treatable;

    final rawProbs = data['probabilities'];
    final Map<String, double> probabilities = {};
    if (rawProbs is Map) {
      for (final entry in rawProbs.entries) {
        final v = entry.value;
        if (v is num) {
          probabilities[entry.key.toString()] = v.toDouble().clamp(0.0, 1.0);
        }
      }
    }

    final now = DateTime.now();
    final hour = now.hour.toString().padLeft(2, '0');
    final minute = now.minute.toString().padLeft(2, '0');

    final bool isBaglog = data['is_baglog'] is bool
        ? data['is_baglog'] as bool
        : true;
    final bool isValidDiagnosis = data['is_valid'] is bool
        ? data['is_valid'] as bool
        : true;
    final rawBaglogConf = data['baglog_confidence'];
    final double? baglogConfidence = rawBaglogConf is num
        ? rawBaglogConf.toDouble().clamp(0.0, 1.0)
        : null;

    return ScanResult(
      id: 'scan_${now.millisecondsSinceEpoch}',
      diagnosisName: !isBaglog
          ? 'Bukan Baglog Jamur Tiram'
          : !isValidDiagnosis
              ? 'Tidak Yakin / Perlu Cek Manual'
              : (data['diagnosis_name']?.toString() ?? 'Baglog Terdeteksi'),
      scientificName: (!isBaglog || !isValidDiagnosis)
          ? ''
          : (data['scientific_name']?.toString() ?? ''),
      confidence: !isBaglog
          ? (baglogConfidence ?? 0.0)
          : (confPercent / 100.0).clamp(0.0, 1.0),
      infectionLocation: !isBaglog
          ? 'Objek Non-Baglog'
          : (data['infection_location']?.toString() ?? 'Permukaan Baglog'),
      severity: (!isBaglog || !isValidDiagnosis)
          ? ScanSeverity.treatable
          : severity,
      steps: parsedSteps,
      rack: _formatRackLabel(rack),
      column: column,
      scannedAt: 'Hari ini, $hour:$minute',
      mlLabel: data['ml_label']?.toString(),
      modelVersion: data['model_version']?.toString(),
      probabilities: probabilities,
      description: data['description']?.toString() ??
          data['status']?.toString(),
      isBaglog: isBaglog,
      isValidDiagnosis: isValidDiagnosis,
      baglogConfidence: baglogConfidence,
    );
  }

  /// Mengunggah gambar baglog ke Cloudinary via `/api/v1/uploads/image`
  /// lalu menyimpan metadata scan ke Neon DB via `POST /api/v1/scans`.
  Future<ScanResult> uploadScan({
    required Uint8List bytes,
    ApiClient? api,
    String filename = 'scan.jpg',
    String rack = '1-1-A-1',
    int column = 1,
    String? kumbungId,
    String? kumbungCode,
    int? kumbungNo,
    int? rakNo,
    String? baris,
    int? rowNo,
    String? diagnosisName,
    String? scientificName,
    double? confidenceScore,
    String? infectionLocation,
    String? severity,
    String? notes,
    String? statusTag,
    String scanMethod = 'camera',
    List<ScanStep> steps = const [],
    String? mlLabel,
    String? modelVersion,
  }) async {
    if (api == null || !api.hasToken) {
      throw Exception('Sesi login belum aktif untuk upload ke server.');
    }

    // 1. Upload gambar ke Cloudinary lewat endpoint backend terautentikasi.
    // Jika upload gambar gagal (mis. jaringan lambat / Cloudinary nonaktif), tetap lanjut simpan metadata scan.
    Map<String, dynamic> media = {};
    try {
      try {
        await api.get('/health');
      } catch (_) {}
      http.MultipartRequest buildUploadRequest() {
        final uploadUri = Uri.parse('${api.activeBaseUrl}/api/v1/uploads/image');
        final request = http.MultipartRequest('POST', uploadUri);
        request.headers['Authorization'] = 'Bearer ${api.accessToken}';
        request.fields['upload_type'] = 'scan';
        request.files.add(
          http.MultipartFile.fromBytes(
            'file',
            bytes,
            filename: filename,
            contentType: _detectImageMediaType(bytes, filename),
          ),
        );
        return request;
      }

      var streamed = await api.sendMultipart(
        buildUploadRequest(),
        timeout: const Duration(seconds: 20),
      );
      var uploadRes = await http.Response.fromStream(streamed);
      if (uploadRes.statusCode == 401 && api.hasToken) {
        if (await api.refreshAccessToken()) {
          streamed = await api.sendMultipart(
            buildUploadRequest(),
            timeout: const Duration(seconds: 20),
          );
          uploadRes = await http.Response.fromStream(streamed);
        }
      }
      if (uploadRes.statusCode >= 200 && uploadRes.statusCode < 300) {
        final decodedUpload = jsonDecode(uploadRes.body) as Map<String, dynamic>;
        media = decodedUpload['data'] as Map<String, dynamic>? ?? {};
      } else {
        debugPrint('Upload image failed (HTTP ${uploadRes.statusCode}): ${uploadRes.body}');
      }
    } catch (e) {
      debugPrint('Upload image error (lanjut simpan metadata scan): $e');
    }

    // 2. Simpan metadata scan ke `/api/v1/scans`
    final double? normalizedConfidence = confidenceScore == null
        ? null
        : (confidenceScore > 1.0 ? confidenceScore / 100.0 : confidenceScore)
              .clamp(0.0, 1.0);

    final body = <String, dynamic>{
      'rak_id': rack,
      if (kumbungId != null && kumbungId.isNotEmpty) 'kumbung_id': kumbungId,
      if (kumbungCode != null && kumbungCode.isNotEmpty)
        'kumbung_code': kumbungCode,
      if (kumbungNo != null) 'kumbung_no': kumbungNo,
      if (rakNo != null) 'rak_no': rakNo,
      if (baris != null && baris.isNotEmpty) 'baris': baris,
      'row_no': rowNo ?? 1,
      'column_no': column,
      'diagnosis_name': diagnosisName,
      'scientific_name': scientificName,
      'confidence': normalizedConfidence,
      'severity': severity ?? 'treatable',
      'infection_location': infectionLocation,
      'scan_method': scanMethod == 'manual' ? 'manual' : 'camera',
      'scanned_at': DateTime.now().toUtc().toIso8601String(),
      'image_url': media['image_url'],
      'image_public_id': media['image_public_id'],
      'image_version': media['image_version'],
      'image_thumbnail_url': media['image_thumbnail_url'],
      if (mlLabel != null && mlLabel.isNotEmpty) 'ml_label': mlLabel,
      if (modelVersion != null && modelVersion.isNotEmpty)
        'model_version': modelVersion,
      if (notes != null && notes.isNotEmpty) 'status_note': notes,
      if (statusTag != null && statusTag.isNotEmpty) 'status_tag': statusTag,
      if (steps.isNotEmpty)
        'steps': steps
            .map((s) => {'title': s.title, 'description': s.description})
            .toList(),
    };

    final scanRes = await api.post('/api/v1/scans', body: body);
    if (scanRes.error != null || scanRes.data == null) {
      throw Exception(scanRes.error?.message ?? 'Gagal menyimpan data scan');
    }

    return _mapJsonToScanResult(scanRes.data as Map<String, dynamic>);
  }

  /// Menyimpan catatan inspeksi manual ke `/api/v1/scans`.
  Future<HistoryItem> createManualScan({
    required ApiClient api,
    required String rack,
    required int column,
    String? kumbungId,
    String? kumbungCode,
    int? kumbungNo,
    int? rakNo,
    String? baris,
    int? rowNo,
    required String diagnosisName,
    String? scientificName,
    required String severity,
    String? infectionLocation,
    String? note,
    List<ScanStep> steps = const [],
    DateTime? scannedAt,
  }) async {
    if (!api.hasToken) {
      throw Exception('Sesi login belum aktif.');
    }

    final body = <String, dynamic>{
      'rak_id': rack,
      if (kumbungId != null && kumbungId.isNotEmpty) 'kumbung_id': kumbungId,
      if (kumbungCode != null && kumbungCode.isNotEmpty)
        'kumbung_code': kumbungCode,
      if (kumbungNo != null) 'kumbung_no': kumbungNo,
      if (rakNo != null) 'rak_no': rakNo,
      if (baris != null && baris.isNotEmpty) 'baris': baris,
      'row_no': rowNo ?? 1,
      'column_no': column,
      'diagnosis_name': diagnosisName,
      if (scientificName != null && scientificName.isNotEmpty)
        'scientific_name': scientificName,
      'severity': severity,
      if (infectionLocation != null && infectionLocation.isNotEmpty)
        'infection_location': infectionLocation,
      'scan_method': 'manual',
      'scanned_at': (scannedAt ?? DateTime.now()).toUtc().toIso8601String(),
      if (note != null && note.isNotEmpty) 'status_note': note,
      'status_tag': 'Inspeksi Manual',
      if (steps.isNotEmpty)
        'steps': steps
            .map((s) => {'title': s.title, 'description': s.description})
            .toList(),
    };

    final res = await api.post('/api/v1/scans', body: body);
    if (res.error != null || res.data == null) {
      throw Exception(res.error?.message ?? 'Gagal menyimpan inspeksi manual');
    }

    return mapJsonToHistoryItem(res.data as Map<String, dynamic>);
  }

  /// Mengambil seluruh riwayat hasil pemindaian dari `/api/v1/scans`.
  Future<List<HistoryItem>> fetchScanHistory({
    ApiClient? api,
    String? kumbungId,
  }) async {
    if (api == null || !api.hasToken) {
      throw Exception('Belum terautentikasi ke server.');
    }

    final res = await api.get('/api/v1/scans', query: {
      'limit': '100',
      if (kumbungId != null && kumbungId.isNotEmpty) 'kumbung_id': kumbungId,
    });
    if (res.error != null) {
      throw Exception(res.error!.message);
    }

    final list = res.data as List<dynamic>? ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(mapJsonToHistoryItem)
        .toList();
  }

  /// Memperbarui status tindak lanjut scan di `/api/v1/scans/{id}`.
  Future<bool> updateScanStatus(
    String id, {
    required String status,
    String? note,
    String? tag,
    ApiClient? api,
  }) async {
    if (api == null || !api.hasToken) return false;
    try {
      final res = await api.patch(
        '/api/v1/scans/$id',
        body: {'status': status, 'status_note': ?note, 'status_tag': ?tag},
      );
      return res.error == null;
    } catch (e) {
      debugPrint('ScanApiService: updateScanStatus error: $e');
      return false;
    }
  }

  /// Menghapus rekaman scan dari Neon DB via `DELETE /api/v1/scans/{id}`.
  Future<bool> deleteScan(String id, {ApiClient? api}) async {
    if (api == null || !api.hasToken) return false;
    try {
      final res = await api.delete('/api/v1/scans/$id');
      return res.error == null;
    } catch (e) {
      debugPrint('ScanApiService: deleteScan error: $e');
      return false;
    }
  }

  List<ScanStep> _parseSteps(
    dynamic rawSteps, {
    bool withDefaultFallback = true,
  }) {
    List<ScanStep> parsedSteps = [];

    if (rawSteps is List) {
      parsedSteps = rawSteps
          .map((s) {
            if (s is Map) {
              return ScanStep(
                title: s['title']?.toString() ?? '',
                description: s['description']?.toString() ?? '',
              );
            }
            return ScanStep(title: s.toString(), description: '');
          })
          .where((s) => s.title.isNotEmpty || s.description.isNotEmpty)
          .toList();
    } else if (rawSteps is String && rawSteps.isNotEmpty) {
      try {
        final list = jsonDecode(rawSteps) as List;
        parsedSteps = list
            .map((s) {
              if (s is Map) {
                return ScanStep(
                  title: s['title']?.toString() ?? '',
                  description: s['description']?.toString() ?? '',
                );
              }
              return ScanStep(title: s.toString(), description: '');
            })
            .where((s) => s.title.isNotEmpty || s.description.isNotEmpty)
            .toList();
      } catch (_) {}
    }

    if (parsedSteps.isEmpty && withDefaultFallback) {
      parsedSteps = const [
        ScanStep(
          title: 'Pindahkan ke Rak Karantina',
          description:
              'Pisahkan baglog dari rak utama untuk mencegah penularan spora.',
        ),
        ScanStep(
          title: 'Observasi 48 Jam',
          description: 'Pantau pertumbuhan miselium; buang bila bercak meluas.',
        ),
      ];
    }

    return parsedSteps;
  }

  double _normalizeConfidencePercent(
    dynamic rawConfidence, {
    double fallback = 94.2,
  }) {
    if (rawConfidence is num) {
      final value = rawConfidence.toDouble();
      return value <= 1.0 ? value * 100.0 : value;
    }
    final parsed = double.tryParse(rawConfidence?.toString() ?? '');
    if (parsed != null) {
      return parsed <= 1.0 ? parsed * 100.0 : parsed;
    }
    return fallback;
  }

  String _formatRackLabel(String? rawRack) {
    final trimmed = rawRack?.trim() ?? '';
    if (trimmed.isEmpty) return '1-1-A-1';
    final parsed = BaglogLocation.tryParseValid(trimmed);
    if (parsed != null) return parsed.code;
    if (trimmed.toLowerCase().startsWith('rak')) return trimmed;
    return 'Rak Kumbung ${trimmed.toUpperCase()}';
  }

  /// Mengonversi payload response Neon DB (`/api/v1/scans`) menjadi [ScanResult].
  ScanResult _mapJsonToScanResult(Map<String, dynamic> json) {
    final parsedSteps = _parseSteps(json['steps'], withDefaultFallback: true);
    final rawConf = json['confidence'] ?? json['confidence_score'];
    final double confPercent = _normalizeConfidencePercent(rawConf);

    final severityStr = (json['severity']?.toString() ?? '').toLowerCase();
    final severity = severityStr == 'healthy'
        ? ScanSeverity.healthy
        : severityStr == 'must_discard'
        ? ScanSeverity.mustDiscard
        : ScanSeverity.treatable;

    final locationValue =
        json['location_code']?.toString() ??
        json['rak_code']?.toString() ??
        json['rack']?.toString();
    final location = locationValue == null
        ? null
        : BaglogLocation.tryParseValid(locationValue);

    return ScanResult(
      id:
          json['id']?.toString() ??
          'scan-${DateTime.now().millisecondsSinceEpoch}',
      diagnosisName: json['diagnosis_name']?.toString() ?? 'Green Mold',
      scientificName: json['scientific_name']?.toString() ?? 'Trichoderma sp.',
      confidence: confPercent / 100.0,
      infectionLocation:
          json['infection_location']?.toString() ?? 'Cincin & Leher Baglog',
      severity: severity,
      steps: parsedSteps,
      rack: _formatRackLabel(locationValue),
      column: json['column_no'] is int
          ? json['column_no'] as int
          : int.tryParse(json['column_no']?.toString() ?? '1') ?? 1,
      location: location,
      scannedAt:
          json['scanned_at']?.toString() ??
          json['created_at']?.toString() ??
          'Baru Saja',
      imageUrl: json['image_url']?.toString(),
    );
  }

  /// Mengonversi payload response Neon DB menjadi model [HistoryItem].
  HistoryItem mapJsonToHistoryItem(Map<String, dynamic> json) {
    final severityStr = (json['severity']?.toString() ?? '').toLowerCase();
    final statusCode = (json['status']?.toString() ?? '').toLowerCase();
    final scanMethod = (json['scan_method']?.toString() ?? 'camera')
        .toLowerCase();
    final isManual = scanMethod == 'manual';

    String badge;
    String tone;
    HistorySectionCategory category;
    String status;
    String? actionLabel;

    if (statusCode == 'discarded') {
      badge = 'Telah Dibuang';
      tone = 'danger';
      category = HistorySectionCategory.archived;
      status = 'Status: Baglog telah dimusnahkan';
      actionLabel = null;
    } else if (statusCode == 'recovered') {
      badge = 'Selesai Diobati';
      tone = 'success';
      category = HistorySectionCategory.recovered;
      status = 'Miselium Kembali Merambat Aktif';
      actionLabel = null;
    } else if (statusCode == 'archived') {
      if (severityStr == 'healthy') {
        badge = 'Sehat';
        tone = 'success';
        category = HistorySectionCategory.recovered;
        status = 'Baglog dalam kondisi sehat produktif';
        actionLabel = null;
      } else if (severityStr == 'must_discard') {
        badge = 'Telah Dibuang';
        tone = 'danger';
        category = HistorySectionCategory.archived;
        status = 'Status: Baglog telah dimusnahkan';
        actionLabel = null;
      } else {
        badge = 'Selesai Diobati';
        tone = 'success';
        category = HistorySectionCategory.recovered;
        status = 'Miselium Kembali Merambat Aktif';
        actionLabel = null;
      }
    } else if (severityStr == 'must_discard') {
      badge = 'Harus Dibuang';
      tone = 'danger';
      category = HistorySectionCategory.actionRequired;
      status = 'Status: Menunggu Pemusnahan';
      actionLabel = 'Konfirmasi Buang Baglog';
    } else if (severityStr == 'recovered') {
      badge = 'Selesai Diobati';
      tone = 'success';
      category = HistorySectionCategory.recovered;
      status = 'Miselium Kembali Merambat Aktif';
      actionLabel = null;
    } else if (severityStr == 'healthy') {
      badge = 'Sehat';
      tone = 'success';
      category = HistorySectionCategory.recovered;
      status = 'Baglog dalam kondisi sehat produktif';
      actionLabel = null;
    } else {
      badge = 'Bisa Diobati';
      tone = 'warning';
      category = HistorySectionCategory.actionRequired;
      status = 'Status: Menunggu Desinfeksi';
      actionLabel = 'Konfirmasi Selesai Diobati';
    }

    // Format tanggal jika ada (`scanned_at` atau `created_at`)
    String whenStr = 'Baru Saja';
    DateTime? parsedCreatedAt;
    final rawDate =
        json['scanned_at']?.toString() ?? json['created_at']?.toString();
    if (rawDate != null && rawDate.isNotEmpty) {
      try {
        final dt = DateTime.parse(rawDate).toLocal();
        parsedCreatedAt = dt;
        const months = [
          'Jan',
          'Feb',
          'Mar',
          'Apr',
          'Mei',
          'Jun',
          'Jul',
          'Agu',
          'Sep',
          'Okt',
          'Nov',
          'Des',
        ];
        final hour = dt.hour.toString().padLeft(2, '0');
        final min = dt.minute.toString().padLeft(2, '0');
        whenStr = '${dt.day} ${months[dt.month - 1]}, $hour:$min WIB';
      } catch (_) {
        whenStr = rawDate;
      }
    }

    final int col = json['column_no'] is int
        ? json['column_no'] as int
        : int.tryParse(json['column_no']?.toString() ?? '1') ?? 1;

    final diagnosisName =
        json['diagnosis_name']?.toString().trim().isNotEmpty == true
        ? json['diagnosis_name'].toString().trim()
        : 'Pemeriksaan Visual';
    final scientificName = json['scientific_name']?.toString().trim();
    final hasScientific = scientificName != null && scientificName.isNotEmpty;

    final rawConf = json['confidence'] ?? json['confidence_score'];
    final double? confPercent = rawConf != null
        ? _normalizeConfidencePercent(rawConf)
        : null;

    final infectionLocation = json['infection_location']?.toString().trim();
    final parsedSteps = _parseSteps(json['steps'], withDefaultFallback: false);

    final rawNote = (json['status_note'] ?? json['notes'])?.toString().trim();
    final rawTag = json['status_tag']?.toString().trim();
    final rawId = json['id'];
    final itemId = rawId is int ? 'neon-$rawId' : rawId.toString();

    final rackValue =
        json['location_code']?.toString() ??
        json['rak_code']?.toString() ??
        json['rack']?.toString();

    return HistoryItem(
      id: itemId,
      name: diagnosisName,
      badge: badge,
      tone: tone,
      when: whenStr,
      rack: _formatRackLabel(rackValue),
      col: col,
      category: category,
      status: status,
      tag: (rawTag != null && rawTag.isNotEmpty)
          ? rawTag
          : (isManual ? 'Inspeksi Manual' : null),
      note: (rawNote != null && rawNote.isNotEmpty)
          ? rawNote
          : (isManual
                ? 'Dicatat melalui inspeksi manual kumbung.'
                : confPercent != null
                ? 'Hasil deteksi tersimpan dengan tingkat akurasi ${confPercent.toStringAsFixed(1)}%.'
                : null),
      actionLabel: actionLabel,
      isInitiallyExpanded: false,
      imageUrl:
          json['image_url']?.toString() ??
          json['image_thumbnail_url']?.toString(),
      diagnosisName: diagnosisName,
      scientificName: hasScientific ? scientificName : null,
      confidenceScore: confPercent,
      infectionLocation:
          (infectionLocation != null && infectionLocation.isNotEmpty)
          ? infectionLocation
          : null,
      steps: parsedSteps,
      createdAt: parsedCreatedAt,
      isManual: isManual,
    );
  }
}
