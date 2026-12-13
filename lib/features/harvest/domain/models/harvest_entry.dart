import '../../../../core/format/format_helper.dart';

/// Jenis entri transaksi pada modul Transaksi Panen & Penjualan.
enum HarvestTransactionType {
  harvest,
  sale,
  legacy;

  /// Nilai canonical Bahasa Indonesia untuk database & API.
  String get apiValue => switch (this) {
        HarvestTransactionType.harvest => 'panen',
        HarvestTransactionType.sale => 'penjualan',
        HarvestTransactionType.legacy => 'lama',
      };

  static HarvestTransactionType fromApi(String? raw) {
    return switch ((raw ?? '').trim().toLowerCase()) {
      'panen' || 'harvest' => HarvestTransactionType.harvest,
      'penjualan' || 'sale' => HarvestTransactionType.sale,
      _ => HarvestTransactionType.legacy,
    };
  }
}

/// Ringkasan stok hasil panen yang belum terjual.
class HarvestStockSummary {
  final double totalHarvestedKg;
  final double totalSoldKg;

  const HarvestStockSummary({
    required this.totalHarvestedKg,
    required this.totalSoldKg,
  });

  double get availableKg {
    final diff = totalHarvestedKg - totalSoldKg;
    if (diff < 0.0001) return 0.0;
    return double.parse(diff.toStringAsFixed(2));
  }
}

HarvestStockSummary computeHarvestStockSummary(
  Iterable<HarvestEntry> entries, {
  String? excludeId,
}) {
  var harvested = 0.0;
  var sold = 0.0;
  for (final entry in entries) {
    if (excludeId != null && entry.id == excludeId) continue;
    if (entry.countsTowardHarvestStock) harvested += entry.weightKg;
    if (entry.countsTowardSoldStock) sold += entry.weightKg;
  }
  return HarvestStockSummary(
    totalHarvestedKg: double.parse(harvested.toStringAsFixed(2)),
    totalSoldKg: double.parse(sold.toStringAsFixed(2)),
  );
}

enum BuyerTrendDirection { up, down, steady, isNew }

/// Agregasi penjualan, rasio kontribusi, dan tren naik/turun tiap pembeli.
class BuyerSalesStat {
  final String buyerName;
  final double totalKg;
  final int totalIncome;
  final int avgPricePerKg;
  final int transactionCount;
  final double shareRatio;
  final double prevKg;
  final int prevIncome;
  final double deltaKg;
  final double? deltaPct;

  const BuyerSalesStat({
    required this.buyerName,
    required this.totalKg,
    required this.totalIncome,
    required this.avgPricePerKg,
    required this.transactionCount,
    required this.shareRatio,
    required this.prevKg,
    required this.prevIncome,
    required this.deltaKg,
    required this.deltaPct,
  });

  double get sharePct => shareRatio * 100;

  BuyerTrendDirection get trendDirection {
    if (prevKg <= 0) return BuyerTrendDirection.isNew;
    if (deltaKg > 0.05) return BuyerTrendDirection.up;
    if (deltaKg < -0.05) return BuyerTrendDirection.down;
    return BuyerTrendDirection.steady;
  }

  String get trendLabel {
    if (prevKg <= 0) return 'Baru';
    final pct = deltaPct ?? 0.0;
    if (deltaKg > 0.05) {
      return 'Naik +${pct.toStringAsFixed(1).replaceAll('.', ',')}%';
    }
    if (deltaKg < -0.05) {
      return 'Turun ${pct.toStringAsFixed(1).replaceAll('.', ',')}%';
    }
    return 'Stabil 0%';
  }
}

List<BuyerSalesStat> computeBuyerSalesStats(
  Iterable<HarvestEntry> currentEntries, {
  Iterable<HarvestEntry> previousEntries = const [],
}) {
  String resolveBuyerName(HarvestEntry e) {
    final trimmed = e.buyer?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : 'Tengkulak Margo';
  }

  final prevKgByKey = <String, double>{};
  final prevIncomeByKey = <String, int>{};
  for (final e in previousEntries) {
    if (!e.countsTowardSoldStock) continue;
    final key = resolveBuyerName(e).toLowerCase();
    prevKgByKey[key] = (prevKgByKey[key] ?? 0.0) + e.weightKg;
    prevIncomeByKey[key] = (prevIncomeByKey[key] ?? 0) + e.grossIncome;
  }

  final namesByKey = <String, String>{};
  final kgByKey = <String, double>{};
  final incomeByKey = <String, int>{};
  final countByKey = <String, int>{};
  var grandSoldKg = 0.0;

  for (final e in currentEntries) {
    if (!e.countsTowardSoldStock) continue;
    final display = resolveBuyerName(e);
    final key = display.toLowerCase();
    namesByKey.putIfAbsent(key, () => display);
    kgByKey[key] = (kgByKey[key] ?? 0.0) + e.weightKg;
    incomeByKey[key] = (incomeByKey[key] ?? 0) + e.grossIncome;
    countByKey[key] = (countByKey[key] ?? 0) + 1;
    grandSoldKg += e.weightKg;
  }

  final stats = <BuyerSalesStat>[];
  for (final key in namesByKey.keys) {
    final kg = kgByKey[key] ?? 0.0;
    final income = incomeByKey[key] ?? 0;
    final count = countByKey[key] ?? 0;
    final prevKg = prevKgByKey[key] ?? 0.0;
    final prevIncome = prevIncomeByKey[key] ?? 0;
    final deltaKg = kg - prevKg;
    final double? deltaPct = prevKg > 0 ? ((kg - prevKg) / prevKg) * 100 : null;

    stats.add(
      BuyerSalesStat(
        buyerName: namesByKey[key]!,
        totalKg: double.parse(kg.toStringAsFixed(2)),
        totalIncome: income,
        avgPricePerKg: kg > 0 ? (income / kg).round() : 0,
        transactionCount: count,
        shareRatio: grandSoldKg > 0 ? (kg / grandSoldKg).clamp(0.0, 1.0) : 0.0,
        prevKg: double.parse(prevKg.toStringAsFixed(2)),
        prevIncome: prevIncome,
        deltaKg: double.parse(deltaKg.toStringAsFixed(2)),
        deltaPct: deltaPct,
      ),
    );
  }

  stats.sort((a, b) {
    final cmpKg = b.totalKg.compareTo(a.totalKg);
    return cmpKg != 0 ? cmpKg : b.totalIncome.compareTo(a.totalIncome);
  });
  return stats;
}

/// Satu catatan transaksi panen atau penjualan pada fitur Transaksi.
class HarvestEntry {
  final String id;
  final DateTime dateTime;
  final HarvestTransactionType transactionType;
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
    HarvestTransactionType? transactionType,
    required this.weightKg,
    required this.pricePerKg,
    int? grossIncome,
    this.note,
    this.buyer,
    String? customDate,
  })  : dateTime = dateTime ?? DateTime.now(),
        customDate = customDate ?? date,
        transactionType = transactionType ??
            (pricePerKg <= 0
                ? HarvestTransactionType.harvest
                : HarvestTransactionType.legacy),
        id = id ?? '${(dateTime ?? DateTime.now()).millisecondsSinceEpoch}_$weightKg',
        grossIncome = (transactionType == HarvestTransactionType.harvest)
            ? 0
            : (grossIncome ?? (weightKg * pricePerKg).round());

  bool get isHarvestRecord => transactionType == HarvestTransactionType.harvest;
  bool get isSaleRecord => transactionType == HarvestTransactionType.sale;
  bool get countsTowardHarvestStock =>
      transactionType == HarvestTransactionType.harvest ||
      transactionType == HarvestTransactionType.legacy;
  bool get countsTowardSoldStock =>
      transactionType == HarvestTransactionType.sale ||
      transactionType == HarvestTransactionType.legacy;

  factory HarvestEntry.fromJson(Map<String, dynamic> map) {
    final rawDt = DateTime.tryParse(map['harvested_at'] as String? ?? '');
    final dt = rawDt != null ? rawDt.toLocal() : DateTime.now();
    final price = (map['price_per_kg'] as num?)?.toInt() ?? 0;
    final rawType = map['transaction_type'] as String?;
    final parsedType = rawType != null
        ? HarvestTransactionType.fromApi(rawType)
        : (price <= 0
            ? HarvestTransactionType.harvest
            : HarvestTransactionType.legacy);
    final rawBuyer = (map['buyer_name'] ?? map['buyer']) as String?;
    final cleanBuyer =
        (rawBuyer != null && rawBuyer.trim().isNotEmpty) ? rawBuyer.trim() : null;

    return HarvestEntry(
      id: map['id']?.toString(),
      dateTime: dt,
      transactionType: parsedType,
      weightKg: (map['weight_kg'] as num?)?.toDouble() ?? 0.0,
      pricePerKg: price,
      grossIncome: (map['gross_income'] as num?)?.toInt(),
      note: map['note'] as String?,
      buyer: parsedType == HarvestTransactionType.harvest
          ? null
          : (cleanBuyer ?? 'Tengkulak Margo'),
    );
  }

  HarvestEntry copyWith({
    String? id,
    DateTime? dateTime,
    HarvestTransactionType? transactionType,
    double? weightKg,
    int? pricePerKg,
    int? grossIncome,
    String? note,
    bool clearNote = false,
    String? buyer,
    bool clearBuyer = false,
    String? customDate,
  }) {
    final nextType = transactionType ?? this.transactionType;
    final nextWeight = weightKg ?? this.weightKg;
    final nextPrice = nextType == HarvestTransactionType.harvest
        ? 0
        : (pricePerKg ?? this.pricePerKg);
    return HarvestEntry(
      id: id ?? this.id,
      dateTime: dateTime ?? this.dateTime,
      transactionType: nextType,
      weightKg: nextWeight,
      pricePerKg: nextPrice,
      grossIncome: nextType == HarvestTransactionType.harvest
          ? 0
          : (grossIncome ?? (nextWeight * nextPrice).round()),
      note: clearNote ? null : (note ?? this.note),
      buyer: clearBuyer || nextType == HarvestTransactionType.harvest
          ? null
          : (buyer ?? this.buyer),
      customDate: customDate ?? this.customDate,
    );
  }

  String get date => customDate ?? FormatHelper.dateTimeLong(dateTime);
}
