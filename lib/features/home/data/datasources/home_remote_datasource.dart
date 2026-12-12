import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../models/home_summary.dart';

class HomeRemoteDataSource {
  final ApiClient _api;

  HomeRemoteDataSource(this._api);

  Future<HomeSummary> getSummary({DateTime? date, String? kumbungId}) async {
    final res = await _api.get('/api/v1/home/summary', query: {
      if (date != null) 'date': date.toIso8601String().split('T').first,
      if (kumbungId != null && kumbungId.isNotEmpty) 'kumbung_id': kumbungId,
    });
    if (res.error != null || res.data == null) {
      throw ApiException.from(res.error);
    }
    return HomeSummary.fromJson(res.data as Map<String, dynamic>);
  }

  Future<HomeSummary> updateBaglogTotal({
    required int totalBaglog,
    String? kumbungId,
  }) async {
    final res = await _api.patch(
      '/api/v1/home/baglog-total',
      body: {
        'total_baglog': totalBaglog,
        if (kumbungId != null && kumbungId.isNotEmpty) 'kumbung_id': kumbungId,
      },
    );
    if (res.error != null || res.data == null) {
      throw ApiException.from(res.error);
    }
    return HomeSummary.fromJson(res.data as Map<String, dynamic>);
  }

  Future<HomeSummary> updateSelfCheckTarget({
    required int target,
    String? kumbungId,
  }) async {
    final res = await _api.patch(
      '/api/v1/home/self-check-target',
      body: {
        'target': target,
        if (kumbungId != null && kumbungId.isNotEmpty) 'kumbung_id': kumbungId,
      },
    );
    if (res.error != null || res.data == null) {
      throw ApiException.from(res.error);
    }
    return HomeSummary.fromJson(res.data as Map<String, dynamic>);
  }
}
