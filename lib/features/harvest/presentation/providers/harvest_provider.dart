import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_providers.dart';
import '../../data/datasources/harvest_local_datasource.dart';
import '../../data/datasources/harvest_remote_datasource.dart';
import '../../data/repositories/harvest_repository.dart';
import '../../domain/models/harvest_entry.dart';

const Map<String, int> kDefaultBuyerPrices = {
  'Tengkulak Margo': 15000,
  'SPPG': 12000,
  'Pasar': 10000,
};

final harvestLocalDataSourceProvider = Provider<HarvestLocalDataSource>((ref) {
  return HarvestLocalDataSource();
});

final harvestRemoteDataSourceProvider =
    Provider<HarvestRemoteDataSource>((ref) {
  return HarvestRemoteDataSource(ref.watch(apiClientProvider));
});

final harvestRepositoryProvider = Provider<HarvestRepository>((ref) {
  return HarvestRepository(
    ref.watch(harvestLocalDataSourceProvider),
    ref.watch(harvestRemoteDataSourceProvider),
  );
});

/// Sumber tunggal state transaksi panen & penjualan. Nama `harvestListProvider`
/// dipertahankan agar Beranda dan Laporan memakai state yang sama.
final harvestControllerProvider =
    StateNotifierProvider<HarvestController, List<HarvestEntry>>((ref) {
  final activeKumbungId = ref.watch(activeKumbungIdProvider);
  final hasToken = ref.watch(apiClientProvider).hasToken;
  return HarvestController(
    ref.watch(harvestRepositoryProvider),
    activeKumbungId: activeKumbungId,
    hasToken: hasToken,
  );
});

final harvestListProvider = harvestControllerProvider;

/// Ringkasan stok hasil panen tersedia (total panen - total terjual).
final harvestStockSummaryProvider = Provider<HarvestStockSummary>((ref) {
  final entries = ref.watch(harvestControllerProvider);
  return computeHarvestStockSummary(entries);
});

/// Daftar saran pembeli (preset + riwayat kustom) beserta harga terakhir tiap pembeli.
final harvestBuyerDirectoryProvider =
    Provider<({List<String> buyers, Map<String, int> lastPrices})>((ref) {
  final entries = ref.watch(harvestControllerProvider);
  final prices = Map<String, int>.from(kDefaultBuyerPrices);
  final seen = <String>{...kDefaultBuyerPrices.keys};
  final buyers = <String>[...kDefaultBuyerPrices.keys];

  for (final e in entries) {
    if (!e.countsTowardSoldStock) continue;
    final name = e.buyer?.trim();
    if (name == null || name.isEmpty) continue;
    if (!seen.contains(name)) {
      seen.add(name);
      buyers.add(name);
    }
    if (e.pricePerKg > 0 && !prices.containsKey(name)) {
      prices[name] = e.pricePerKg;
    } else if (e.pricePerKg > 0 && kDefaultBuyerPrices.containsKey(name)) {
      // Gunakan harga penjualan terbaru dari riwayat untuk pembeli tersebut
      // (`entries` sudah tersortir paling baru di awal).
      prices[name] = e.pricePerKg;
    }
  }
  return (buyers: buyers, lastPrices: prices);
});

/// Ringkasan rasio & tren transaksi terbaru tiap pembeli dari seluruh riwayat.
final harvestBuyerAnalyticsProvider = Provider<List<BuyerSalesStat>>((ref) {
  final entries = ref.watch(harvestControllerProvider);
  final salesOnly = entries.where((e) => e.countsTowardSoldStock).toList();
  if (salesOnly.isEmpty) return const [];

  // Untuk riwayat kumulatif: bandingkan transaksi paling baru ke buyer tersebut
  // dengan transaksi tepat sebelumnya ke buyer yang sama agar siklus naik/turun terlihat.
  final latestByKey = <String, HarvestEntry>{};
  final prevByKey = <String, HarvestEntry>{};
  for (final e in salesOnly) {
    final name = (e.buyer?.trim().isNotEmpty == true)
        ? e.buyer!.trim()
        : 'Tengkulak Margo';
    final key = name.toLowerCase();
    if (!latestByKey.containsKey(key)) {
      latestByKey[key] = e;
    } else if (!prevByKey.containsKey(key)) {
      prevByKey[key] = e;
    }
  }

  final baseStats = computeBuyerSalesStats(salesOnly);
  return baseStats.map((s) {
    final key = s.buyerName.toLowerCase();
    final latest = latestByKey[key];
    final prev = prevByKey[key];
    if (latest == null || prev == null) {
      return BuyerSalesStat(
        buyerName: s.buyerName,
        totalKg: s.totalKg,
        totalIncome: s.totalIncome,
        avgPricePerKg: s.avgPricePerKg,
        transactionCount: s.transactionCount,
        shareRatio: s.shareRatio,
        prevKg: 0.0,
        prevIncome: 0,
        deltaKg: 0.0,
        deltaPct: null,
      );
    }
    final dKg = latest.weightKg - prev.weightKg;
    final dPct = prev.weightKg > 0 ? (dKg / prev.weightKg) * 100 : null;
    return BuyerSalesStat(
      buyerName: s.buyerName,
      totalKg: s.totalKg,
      totalIncome: s.totalIncome,
      avgPricePerKg: s.avgPricePerKg,
      transactionCount: s.transactionCount,
      shareRatio: s.shareRatio,
      prevKg: prev.weightKg,
      prevIncome: prev.grossIncome,
      deltaKg: double.parse(dKg.toStringAsFixed(2)),
      deltaPct: dPct,
    );
  }).toList();
});

final latestHarvestProvider = Provider<HarvestEntry>((ref) {
  final harvests = ref.watch(harvestControllerProvider);
  if (harvests.isNotEmpty) return harvests.first;
  return HarvestEntry(
    id: 'empty',
    dateTime: DateTime.now(),
    weightKg: 0,
    pricePerKg: 0,
  );
});

class HarvestController extends StateNotifier<List<HarvestEntry>> {
  HarvestController(
    this._repository, {
    this.activeKumbungId,
    this.hasToken = false,
  }) : super(hasToken ? const [] : _repository.getHistory()) {
    fetchRemote();
  }

  final HarvestRepository _repository;
  final String? activeKumbungId;
  final bool hasToken;

  List<HarvestEntry> _sorted(List<HarvestEntry> items) {
    return [...items]..sort((a, b) => b.dateTime.compareTo(a.dateTime));
  }

  Future<void> fetchRemote() async {
    final remoteList = await _repository.fetchRemoteHistory(
      kumbungId: activeKumbungId,
    );
    if (remoteList != null) {
      state = _sorted(remoteList);
    }
  }

  void refresh() => state = _repository.getHistory();

  Future<void> add(HarvestEntry entry) async {
    state = _sorted([entry, ...state]);
    final saved = await _repository.createHarvest(
      entry,
      kumbungId: activeKumbungId,
    );
    if (saved != null) {
      state = _sorted([
        for (final item in state)
          if (item.id == entry.id) saved else item,
      ]);
    }
  }

  void addHarvest(HarvestEntry entry) => add(entry);

  Future<void> updateEntry(HarvestEntry updated) async {
    state = _sorted([
      for (final item in state)
        if (item.id == updated.id) updated else item,
    ]);
    final remoteUpdated = await _repository.updateHarvest(updated);
    if (remoteUpdated != null) {
      state = _sorted([
        for (final item in state)
          if (item.id == updated.id) remoteUpdated else item,
      ]);
    }
  }

  Future<void> remove(String id) async {
    state = state.where((entry) => entry.id != id).toList();
    await _repository.deleteHarvest(id);
  }

  void removeHarvest(String id) => remove(id);
}
