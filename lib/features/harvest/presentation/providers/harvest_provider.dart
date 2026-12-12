import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_providers.dart';
import '../../data/datasources/harvest_local_datasource.dart';
import '../../data/datasources/harvest_remote_datasource.dart';
import '../../data/repositories/harvest_repository.dart';
import '../../domain/models/harvest_entry.dart';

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

/// Sumber tunggal state panen. Nama `harvestListProvider` disediakan agar
/// modul laporan (agregasi mingguan/bulanan) bisa ikut memakai state yang sama.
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
