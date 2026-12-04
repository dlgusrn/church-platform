import '../../../shared/models/church.dart';

abstract interface class ChurchRepository {
  Future<List<Church>> getChurches();
}

abstract interface class ManagedChurchRepository implements ChurchRepository {
  Future<ChurchDetail> detail(String churchId);
  Future<Church> save(
    String churchId,
    ChurchProfile profile, {
    required bool create,
  });
}
