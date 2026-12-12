class RecentHarvest {
  final String id;
  final DateTime harvestedAt;
  final double weightKg;
  final int grossIncome;

  const RecentHarvest({
    required this.id,
    required this.harvestedAt,
    required this.weightKg,
    required this.grossIncome,
  });

  factory RecentHarvest.fromJson(Map<String, dynamic> json) {
    final rawStr = json['harvested_at'] as String? ?? '';
    final parsed = DateTime.tryParse(rawStr) ?? DateTime.now();
    return RecentHarvest(
      id: json['id'] as String? ?? '',
      harvestedAt: parsed.toLocal(),
      weightKg: (json['weight_kg'] as num?)?.toDouble() ?? 0.0,
      grossIncome: (json['gross_income'] as num?)?.toInt() ?? 0,
    );
  }
}

class SelfCheckSummary {
  final int checked;
  final int target;

  const SelfCheckSummary({
    required this.checked,
    required this.target,
  });

  factory SelfCheckSummary.fromJson(Map<String, dynamic> json) {
    return SelfCheckSummary(
      checked: (json['checked'] as num).toInt(),
      target: (json['target'] as num).toInt(),
    );
  }
}

class KumbungIncomeSummary {
  final String kumbungId;
  final String kumbungCode;
  final String kumbungName;
  final double totalKg;
  final int totalIncome;
  final int todayIncome;

  const KumbungIncomeSummary({
    required this.kumbungId,
    required this.kumbungCode,
    required this.kumbungName,
    this.totalKg = 0.0,
    this.totalIncome = 0,
    this.todayIncome = 0,
  });

  factory KumbungIncomeSummary.fromJson(Map<String, dynamic> json) {
    return KumbungIncomeSummary(
      kumbungId: json['kumbung_id']?.toString() ?? '',
      kumbungCode: json['kumbung_code']?.toString() ?? '',
      kumbungName: json['kumbung_name']?.toString() ?? 'Kumbung',
      totalKg: (json['total_kg'] as num?)?.toDouble() ?? 0.0,
      totalIncome: (json['total_income'] as num?)?.toInt() ?? 0,
      todayIncome: (json['today_income'] as num?)?.toInt() ?? 0,
    );
  }
}

class HomeSummary {
  final String date;
  final double todayKg;
  final int todayIncome;
  final double deltaPct;
  final String? kumbungId;
  final String kumbungName;
  final String? batchId;
  final String? batchCode;
  final int totalKumbungBaglogs;
  final int activeBaglogs;
  final int healthyBaglogs;
  final int contaminatedBaglogs;
  final Map<String, int> baglogBreakdown;
  final SelfCheckSummary selfCheck;
  final List<RecentHarvest> recentHarvests;
  final bool hasServerTotalField;
  final int allKumbungsTotalIncome;
  final double allKumbungsTotalKg;
  final int allKumbungsTodayIncome;
  final List<KumbungIncomeSummary> kumbungIncomes;

  const HomeSummary({
    required this.date,
    required this.todayKg,
    required this.todayIncome,
    required this.deltaPct,
    this.kumbungId,
    this.kumbungName = 'Kumbung...',
    this.batchId,
    this.batchCode,
    this.totalKumbungBaglogs = 0,
    required this.activeBaglogs,
    required this.healthyBaglogs,
    required this.contaminatedBaglogs,
    required this.baglogBreakdown,
    required this.selfCheck,
    required this.recentHarvests,
    this.hasServerTotalField = true,
    this.allKumbungsTotalIncome = 0,
    this.allKumbungsTotalKg = 0.0,
    this.allKumbungsTodayIncome = 0,
    this.kumbungIncomes = const [],
  });

  factory HomeSummary.fromJson(Map<String, dynamic> json) {
    final breakdownRaw = json['baglog_breakdown'] as Map<String, dynamic>? ?? {};
    final breakdown = breakdownRaw.map(
      (key, value) => MapEntry(key, (value as num).toInt()),
    );

    final harvestsRaw = json['recent_harvests'] as List<dynamic>? ?? [];
    final harvests = harvestsRaw
        .map((e) => RecentHarvest.fromJson(e as Map<String, dynamic>))
        .toList();

    final hasServerTotal = json.containsKey('total_kumbung_baglogs') &&
        json['total_kumbung_baglogs'] != null;
    final parsedActive = (json['active_baglogs'] as num?)?.toInt() ?? 0;
    final parsedHealthy = (json['healthy_baglogs'] as num?)?.toInt() ?? 0;
    final parsedTotalKumbung = hasServerTotal
        ? (json['total_kumbung_baglogs'] as num).toInt()
        : (parsedActive > 0
            ? parsedActive
            : parsedHealthy +
                ((breakdown['bisa_diobati'] ?? 0) +
                    (breakdown['sedang_diobati'] ?? 0) +
                    (breakdown['afkir'] ?? 0) +
                    (breakdown['dibuang'] ?? 0)));

    final incomesRaw = json['kumbung_incomes'] as List<dynamic>? ?? [];
    final incomes = incomesRaw
        .whereType<Map<String, dynamic>>()
        .map(KumbungIncomeSummary.fromJson)
        .toList();

    return HomeSummary(
      date: json['date'] as String? ?? '',
      todayKg: (json['today_kg'] as num?)?.toDouble() ?? 0.0,
      todayIncome: (json['today_income'] as num?)?.toInt() ?? 0,
      deltaPct: (json['delta_pct'] as num?)?.toDouble() ?? 0.0,
      kumbungId: json['kumbung_id'] as String?,
      kumbungName: (json['kumbung_name'] as String?)?.trim().isNotEmpty == true
          ? json['kumbung_name'] as String
          : 'Kumbung...',
      batchId: json['batch_id'] as String?,
      batchCode: json['batch_code'] as String?,
      totalKumbungBaglogs: parsedTotalKumbung,
      activeBaglogs: parsedActive,
      healthyBaglogs: parsedHealthy,
      contaminatedBaglogs: (json['contaminated_baglogs'] as num?)?.toInt() ?? 0,
      baglogBreakdown: breakdown,
      selfCheck: SelfCheckSummary.fromJson(
          json['self_check'] as Map<String, dynamic>? ?? {'checked': 0, 'target': 0}),
      recentHarvests: harvests,
      hasServerTotalField: hasServerTotal,
      allKumbungsTotalIncome:
          (json['all_kumbungs_total_income'] as num?)?.toInt() ?? 0,
      allKumbungsTotalKg:
          (json['all_kumbungs_total_kg'] as num?)?.toDouble() ?? 0.0,
      allKumbungsTodayIncome:
          (json['all_kumbungs_today_income'] as num?)?.toInt() ?? 0,
      kumbungIncomes: incomes,
    );
  }

  /// Returns a copy with baglog cycle metrics recalculated using the
  /// kumbung total + dynamic treatable & discarded counts from scan history.
  HomeSummary withBaglogCycle({
    required int totalKumbungBaglogs,
    required int treatable,
    required int discarded,
    SelfCheckSummary? selfCheck,
  }) {
    final safeTotal = totalKumbungBaglogs < 0 ? 0 : totalKumbungBaglogs;
    final safeTreatable = treatable < 0 ? 0 : treatable;
    final safeDiscarded = discarded < 0 ? 0 : discarded;
    final safeHealthy =
        (safeTotal - safeTreatable - safeDiscarded).clamp(0, safeTotal);

    return HomeSummary(
      date: date,
      todayKg: todayKg,
      todayIncome: todayIncome,
      deltaPct: deltaPct,
      kumbungId: kumbungId,
      kumbungName: kumbungName,
      batchId: batchId,
      batchCode: batchCode,
      totalKumbungBaglogs: safeTotal,
      activeBaglogs: safeHealthy,
      healthyBaglogs: safeHealthy,
      contaminatedBaglogs: safeTreatable + safeDiscarded,
      baglogBreakdown: {
        'sehat': safeHealthy,
        'bisa_diobati': safeTreatable,
        'dibuang': safeDiscarded,
      },
      selfCheck: selfCheck ?? this.selfCheck,
      recentHarvests: recentHarvests,
      hasServerTotalField: true,
      allKumbungsTotalIncome: allKumbungsTotalIncome,
      allKumbungsTotalKg: allKumbungsTotalKg,
      allKumbungsTodayIncome: allKumbungsTodayIncome,
      kumbungIncomes: kumbungIncomes,
    );
  }

  /// Returns a copy with updated daily self-check progress & target.
  HomeSummary withSelfCheck({
    required int checked,
    required int target,
  }) {
    return HomeSummary(
      date: date,
      todayKg: todayKg,
      todayIncome: todayIncome,
      deltaPct: deltaPct,
      kumbungId: kumbungId,
      kumbungName: kumbungName,
      batchId: batchId,
      batchCode: batchCode,
      totalKumbungBaglogs: totalKumbungBaglogs,
      activeBaglogs: activeBaglogs,
      healthyBaglogs: healthyBaglogs,
      contaminatedBaglogs: contaminatedBaglogs,
      baglogBreakdown: baglogBreakdown,
      selfCheck: SelfCheckSummary(
        checked: checked < 0 ? 0 : checked,
        target: target < 1 ? 1 : target,
      ),
      recentHarvests: recentHarvests,
      hasServerTotalField: hasServerTotalField,
      allKumbungsTotalIncome: allKumbungsTotalIncome,
      allKumbungsTotalKg: allKumbungsTotalKg,
      allKumbungsTodayIncome: allKumbungsTodayIncome,
      kumbungIncomes: kumbungIncomes,
    );
  }

  /// Derived: treatable baglogs = bisa_diobati + sedang_diobati
  int get treatableBaglogs =>
      (baglogBreakdown['bisa_diobati'] ?? 0) +
      (baglogBreakdown['sedang_diobati'] ?? 0);

  /// Derived: discarded baglogs = afkir + dibuang
  int get discardedBaglogs =>
      (baglogBreakdown['afkir'] ?? 0) + (baglogBreakdown['dibuang'] ?? 0);

  /// Denominator for progress bars and health ratio
  int get effectiveTotalKumbung => totalKumbungBaglogs > 0
      ? totalKumbungBaglogs
      : (healthyBaglogs + treatableBaglogs + discardedBaglogs);

  /// Derived: health ratio against initial kumbung stock
  double get healthRatio => effectiveTotalKumbung > 0
      ? (healthyBaglogs / effectiveTotalKumbung).clamp(0.0, 1.0)
      : 0.0;

  /// Derived: price per kg
  int get pricePerKg =>
      todayKg > 0 ? (todayIncome / todayKg).round() : 0;
}
