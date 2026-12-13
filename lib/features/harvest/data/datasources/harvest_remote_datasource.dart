import '../../../../core/network/api_client.dart';
import '../../domain/models/harvest_entry.dart';

class HarvestRemoteDataSource {
  final ApiClient _api;

  HarvestRemoteDataSource(this._api);

  Future<HarvestEntry?> createHarvest(
    HarvestEntry entry, {
    String? kumbungId,
  }) async {
    final res = await _api.post('/api/v1/harvests', body: {
      'harvested_at': entry.dateTime.toIso8601String(),
      'transaction_type': entry.transactionType.apiValue,
      if (entry.buyer != null && entry.buyer!.isNotEmpty)
        'buyer_name': entry.buyer,
      'weight_kg': entry.weightKg,
      'price_per_kg': entry.pricePerKg,
      'note': entry.note,
      if (kumbungId != null && kumbungId.isNotEmpty) 'kumbung_id': kumbungId,
    });
    if (res.error != null) {
      throw Exception(res.error!.message);
    }
    if (res.data is Map<String, dynamic>) {
      return HarvestEntry.fromJson(res.data as Map<String, dynamic>);
    }
    return null;
  }

  Future<HarvestEntry?> updateHarvest(HarvestEntry entry) async {
    final res = await _api.patch(
      '/api/v1/harvests/${entry.id}',
      body: {
        'harvested_at': entry.dateTime.toIso8601String(),
        'transaction_type': entry.transactionType.apiValue,
        'buyer_name': entry.buyer ?? '',
        'weight_kg': entry.weightKg,
        'price_per_kg': entry.pricePerKg,
        'note': entry.note ?? '',
      },
    );
    if (res.error != null) {
      throw Exception(res.error!.message);
    }
    if (res.data is Map<String, dynamic>) {
      return HarvestEntry.fromJson(res.data as Map<String, dynamic>);
    }
    return null;
  }

  Future<void> deleteHarvest(String id) async {
    final res = await _api.delete('/api/v1/harvests/$id');
    if (res.error != null) {
      throw Exception(res.error!.message);
    }
  }

  Future<List<HarvestEntry>> fetchHarvests({String? kumbungId}) async {
    final res = await _api.get('/api/v1/harvests', query: {
      if (kumbungId != null && kumbungId.isNotEmpty) 'kumbung_id': kumbungId,
    });
    if (res.error != null || res.data == null) {
      throw Exception(res.error?.message ?? 'Gagal memuat data transaksi');
    }

    final list = res.data as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(HarvestEntry.fromJson)
        .toList();
  }
}
