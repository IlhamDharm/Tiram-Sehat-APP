import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_providers.dart';
import '../../../harvest/presentation/providers/harvest_provider.dart';
import '../../../history/domain/models/history_item.dart';
import '../../../history/presentation/providers/history_provider.dart';
import '../../../scan/data/services/offline_sync_manager.dart';
import '../../data/datasources/home_remote_datasource.dart';
import '../../data/models/home_summary.dart';
import '../../data/repositories/home_repository.dart';

class BaglogHistoryCounts {
  final int treatable;
  final int discarded;

  const BaglogHistoryCounts({
    required this.treatable,
    required this.discarded,
  });
}

bool isLocalOnlyHistoryId(String id) =>
    id.startsWith('h-') || id.startsWith('scan-') || id.startsWith('manual-');

/// Menghitung jumlah baglog `Bisa Diobati` dan `Afkir / Dibuang` dari daftar Riwayat.
BaglogHistoryCounts computeHistoryCycleCounts(
  List<HistoryItem> items, {
  bool onlyUnsyncedLocal = false,
}) {
  var treatable = 0;
  var discarded = 0;

  for (final item in items) {
    if (onlyUnsyncedLocal &&
        (!isLocalOnlyHistoryId(item.id) ||
            OfflineSyncManager().isSyncedId(item.id))) {
      continue;
    }

    final badgeLower = item.badge.trim().toLowerCase();
    final isMustDiscard = badgeLower == 'harus dibuang';
    final isDiscarded = badgeLower == 'telah dibuang';

    if (isMustDiscard || isDiscarded) {
      discarded++;
    } else if (item.category == HistorySectionCategory.actionRequired) {
      treatable++;
    }
  }

  return BaglogHistoryCounts(treatable: treatable, discarded: discarded);
}

/// Menghitung jumlah pengecekan baglog (scan kamera & inspeksi manual) yang
/// dilakukan pada hari ini dari daftar Riwayat.
int countTodayHistoryChecks(
  List<HistoryItem> items, {
  DateTime? today,
  bool onlyUnsyncedLocal = false,
}) {
  final refDay = today ?? DateTime.now();
  var count = 0;

  for (final item in items) {
    if (onlyUnsyncedLocal &&
        (!isLocalOnlyHistoryId(item.id) ||
            OfflineSyncManager().isSyncedId(item.id))) {
      continue;
    }

    final created = item.createdAt?.toLocal();
    final isToday = created != null
        ? (created.year == refDay.year &&
            created.month == refDay.month &&
            created.day == refDay.day)
        : item.when.trim().toLowerCase().startsWith('hari ini');

    if (isToday) {
      count++;
    }
  }

  return count;
}

/// Stok awal total baglog kumbung yang diinput manual saat mode offline /
/// belum login / ketika server belum menyediakan field `total_kumbung_baglogs`.
final localKumbungTotalProvider = StateProvider<int?>((ref) => null);

/// Target pengecekan mandiri harian lokal (mode offline / belum login /
/// ketika server belum menyediakan endpoint self-check-target).
final localSelfCheckTargetProvider = StateProvider<int?>((ref) => null);

final homeRemoteDataSourceProvider = Provider<HomeRemoteDataSource>((ref) {
  return HomeRemoteDataSource(ref.watch(apiClientProvider));
});

final homeRepositoryProvider = Provider<HomeRepository>((ref) {
  return HomeRepository(ref.watch(homeRemoteDataSourceProvider));
});

/// Mengambil data mentah ringkasan beranda dari backend.
/// Terpisah dari [homeSummaryProvider] agar perubahan lokal di riwayat tidak
/// memicu request HTTP ulang secara berlebihan.
final homeRemoteSummaryProvider =
    FutureProvider.autoDispose<HomeSummary>((ref) async {
  ref.watch(harvestListProvider);
  ref.watch(scanMutationTickProvider);
  final activeKumbungId = ref.watch(activeKumbungIdProvider);
  return await ref.watch(homeRepositoryProvider).getSummary(
        kumbungId: activeKumbungId,
      );
});

final homeSummaryProvider =
    FutureProvider.autoDispose<HomeSummary>((ref) async {
  final harvests = ref.watch(harvestListProvider);
  final historyItems = ref.watch(historyControllerProvider);
  final localTotal = ref.watch(localKumbungTotalProvider);
  final localSelfCheckTarget = ref.watch(localSelfCheckTargetProvider);

  try {
    final base = await ref.watch(homeRemoteSummaryProvider.future);
    final unsyncedTodayChecks = countTodayHistoryChecks(
      historyItems,
      onlyUnsyncedLocal: true,
    );
    final effectiveSelfCheckTarget = localSelfCheckTarget ??
        (base.selfCheck.target > 0 ? base.selfCheck.target : 100);
    final effectiveSelfCheckChecked =
        base.selfCheck.checked + unsyncedTodayChecks;
    final hasSelfCheckOverride = unsyncedTodayChecks > 0 ||
        localSelfCheckTarget != null ||
        base.selfCheck.target <= 0;
    final updatedSelfCheck = SelfCheckSummary(
      checked: effectiveSelfCheckChecked,
      target: effectiveSelfCheckTarget,
    );

    if (base.hasServerTotalField) {
      final unsyncedCounts = computeHistoryCycleCounts(
        historyItems,
        onlyUnsyncedLocal: true,
      );
      final effectiveTotal = localTotal ?? base.totalKumbungBaglogs;
      final treatable = base.treatableBaglogs + unsyncedCounts.treatable;
      final discarded = base.discardedBaglogs + unsyncedCounts.discarded;

      if (localTotal != null ||
          unsyncedCounts.treatable > 0 ||
          unsyncedCounts.discarded > 0) {
        return base.withBaglogCycle(
          totalKumbungBaglogs: effectiveTotal,
          treatable: treatable,
          discarded: discarded,
          selfCheck: updatedSelfCheck,
        );
      }
      if (hasSelfCheckOverride) {
        return base.withSelfCheck(
          checked: effectiveSelfCheckChecked,
          target: effectiveSelfCheckTarget,
        );
      }
      return base;
    }

    // Fallback bila terhubung ke backend lama yang belum mendukung total_kumbung_baglogs
    final counts = computeHistoryCycleCounts(historyItems);
    final fallbackTotal = localTotal ?? base.totalKumbungBaglogs;
    return base.withBaglogCycle(
      totalKumbungBaglogs: fallbackTotal,
      treatable: counts.treatable,
      discarded: counts.discarded,
      selfCheck: updatedSelfCheck,
    );
  } catch (_) {
    // Fallback offline: gunakan data transaksi lokal jika ada, atau 0 bila kosong
    final now = DateTime.now();
    bool isSameDay(DateTime dt) =>
        dt.year == now.year && dt.month == now.month && dt.day == now.day;

    final latest = harvests.isNotEmpty ? harvests.first : null;
    final todayKg = harvests
        .where((h) => h.countsTowardHarvestStock && isSameDay(h.dateTime))
        .fold<double>(0.0, (sum, h) => sum + h.weightKg);
    final todayIncome = harvests
        .where((h) => h.countsTowardSoldStock && isSameDay(h.dateTime))
        .fold<int>(0, (sum, h) => sum + h.grossIncome);
    final counts = computeHistoryCycleCounts(historyItems);
    final totalKumbung = localTotal ?? 0;
    final todayChecks = countTodayHistoryChecks(historyItems);
    final effectiveTarget = localSelfCheckTarget ?? 100;

    return HomeSummary(
      date: latest?.date ?? '-',
      todayKg: todayKg,
      todayIncome: todayIncome,
      deltaPct: 0.0,
      kumbungName: 'Kumbung...',
      activeBaglogs: 0,
      healthyBaglogs: 0,
      contaminatedBaglogs: 0,
      baglogBreakdown: const {},
      selfCheck: SelfCheckSummary(
        checked: todayChecks,
        target: effectiveTarget,
      ),
      recentHarvests: harvests
          .where((h) => h.countsTowardSoldStock)
          .map((h) => RecentHarvest(
                id: h.id,
                harvestedAt: h.dateTime,
                weightKg: h.weightKg,
                grossIncome: h.grossIncome,
              ))
          .toList(),
    ).withBaglogCycle(
      totalKumbungBaglogs: totalKumbung,
      treatable: counts.treatable,
      discarded: counts.discarded,
    );
  }
});

/// Controller aksi halaman Beranda (mis. simpan input manual stok awal baglog kumbung).
final homeCycleActionProvider = Provider<HomeCycleAction>((ref) {
  return HomeCycleAction(ref);
});

class HomeCycleAction {
  final Ref _ref;

  HomeCycleAction(this._ref);

  void refresh() {
    _ref.invalidate(homeRemoteSummaryProvider);
    _ref.invalidate(homeSummaryProvider);
  }

  /// Menyimpan total baglog awal untuk satu kumbung (ke backend bila online
  /// & login, atau disimpan ke state lokal bila offline).
  /// Mengembalikan `true` jika berhasil tersinkronisasi ke server.
  Future<bool> saveKumbungTotalBaglogs({
    required int totalBaglog,
    String? kumbungId,
  }) async {
    final safeTotal = totalBaglog < 0 ? 0 : totalBaglog;
    final api = _ref.read(apiClientProvider);

    if (api.hasToken) {
      try {
        await _ref.read(homeRepositoryProvider).updateBaglogTotal(
              totalBaglog: safeTotal,
              kumbungId: kumbungId,
            );
        _ref.read(localKumbungTotalProvider.notifier).state = null;
        refresh();
        return true;
      } catch (_) {
        // Fallback ke penyimpanan lokal bila server tidak terjangkau / belum update.
      }
    }

    _ref.read(localKumbungTotalProvider.notifier).state = safeTotal;
    _ref.invalidate(homeSummaryProvider);
    return false;
  }

  /// Menyimpan target pengecekan mandiri harian (ke backend bila online & login,
  /// atau disimpan ke state lokal bila offline).
  /// Mengembalikan `true` jika berhasil tersinkronisasi ke server.
  Future<bool> saveSelfCheckTarget({
    required int target,
    String? kumbungId,
  }) async {
    final safeTarget = target < 1 ? 1 : target;
    final api = _ref.read(apiClientProvider);

    if (api.hasToken) {
      try {
        await _ref.read(homeRepositoryProvider).updateSelfCheckTarget(
              target: safeTarget,
              kumbungId: kumbungId,
            );
        _ref.read(localSelfCheckTargetProvider.notifier).state = null;
        refresh();
        return true;
      } catch (_) {
        // Fallback ke penyimpanan lokal bila server tidak terjangkau / belum update.
      }
    }

    _ref.read(localSelfCheckTargetProvider.notifier).state = safeTarget;
    _ref.invalidate(homeSummaryProvider);
    return false;
  }
}
