import '../datasources/home_remote_datasource.dart';
import '../models/home_summary.dart';

class HomeRepository {
  final HomeRemoteDataSource _remote;

  HomeRepository(this._remote);

  Future<HomeSummary> getSummary({DateTime? date, String? kumbungId}) async {
    return await _remote.getSummary(date: date, kumbungId: kumbungId);
  }

  Future<HomeSummary> updateBaglogTotal({
    required int totalBaglog,
    String? kumbungId,
  }) async {
    return await _remote.updateBaglogTotal(
      totalBaglog: totalBaglog,
      kumbungId: kumbungId,
    );
  }

  Future<HomeSummary> updateSelfCheckTarget({
    required int target,
    String? kumbungId,
  }) async {
    return await _remote.updateSelfCheckTarget(
      target: target,
      kumbungId: kumbungId,
    );
  }
}
