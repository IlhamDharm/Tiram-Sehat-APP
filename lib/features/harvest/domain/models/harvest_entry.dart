import '../../../../core/format/format_helper.dart';

/// Satu catatan panen/penjualan pada Buku Panen.
///
/// Mendukung dua cara pengisian:
/// - [dateTime] untuk perhitungan laporan dinamis (minggu/bulan/tahun).
/// - [date] untuk teks tanggal yang sudah diformat (mis. hasil input manual).
class HarvestEntry {
  final String id;
  final DateTime dateTime;
  final double weightKg;
  final int pricePerKg;
  final int grossIncome;
  final String? note;
  final String? buyer;
  final String? customDate;

  HarvestEntry({
    String? id,
    DateTime? dateTime,
    String? date,
    required this.weightKg,
    required this.pricePerKg,
    int? grossIncome,
    this.note,
    this.buyer,
    String? customDate,
  })  : dateTime = dateTime ?? DateTime.now(),
        customDate = customDate ?? date,
        id = id ?? '${(dateTime ?? DateTime.now()).millisecondsSinceEpoch}_$weightKg',
        grossIncome = grossIncome ?? (weightKg * pricePerKg).round();

  factory HarvestEntry.fromJson(Map<String, dynamic> map) {
    final rawDt = DateTime.tryParse(map['harvested_at'] as String? ?? '');
    final dt = rawDt != null ? rawDt.toLocal() : DateTime.now();
    return HarvestEntry(
      id: map['id']?.toString(),
      dateTime: dt,
      weightKg: (map['weight_kg'] as num?)?.toDouble() ?? 0.0,
      pricePerKg: (map['price_per_kg'] as num?)?.toInt() ?? 0,
      grossIncome: (map['gross_income'] as num?)?.toInt(),
      note: map['note'] as String?,
      buyer: 'Tengkulak Margomulyo',
    );
  }

  HarvestEntry copyWith({
    String? id,
    DateTime? dateTime,
    double? weightKg,
    int? pricePerKg,
    int? grossIncome,
    String? note,
    bool clearNote = false,
    String? buyer,
    String? customDate,
  }) {
    final nextWeight = weightKg ?? this.weightKg;
    final nextPrice = pricePerKg ?? this.pricePerKg;
    return HarvestEntry(
      id: id ?? this.id,
      dateTime: dateTime ?? this.dateTime,
      weightKg: nextWeight,
      pricePerKg: nextPrice,
      grossIncome: grossIncome ?? (nextWeight * nextPrice).round(),
      note: clearNote ? null : (note ?? this.note),
      buyer: buyer ?? this.buyer,
      customDate: customDate ?? this.customDate,
    );
  }

  String get date => customDate ?? FormatHelper.dateTimeLong(dateTime);
}
