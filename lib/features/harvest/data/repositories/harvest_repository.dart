import '../datasources/harvest_local_datasource.dart';
import '../datasources/harvest_remote_datasource.dart';
import '../../domain/models/harvest_entry.dart';

class HarvestRepository {
  final HarvestLocalDataSource _local;
  final HarvestRemoteDataSource? _remote;

  HarvestRepository(this._local, [this._remote]);

  List<HarvestEntry> getHistory() => _local.getHistory();

  Future<void> createHarvest(HarvestEntry entry, {String? kumbungId}) async {
    if (_remote == null) return;
    try {
      await _remote.createHarvest(entry, kumbungId: kumbungId);
    } catch (_) {
      // Offline fallback: data tetap ada di state lokal
    }
  }

  Future<List<HarvestEntry>?> fetchRemoteHistory({String? kumbungId}) async {
    if (_remote == null) return null;
    try {
      return await _remote.fetchHarvests(kumbungId: kumbungId);
    } catch (_) {
      return null;
    }
  }
}
