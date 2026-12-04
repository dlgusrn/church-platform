import '../../../core/network/api_client.dart';
import '../../../core/network/api_model_mapper.dart';
import '../../../shared/models/church.dart';
import 'church_repository.dart';

class ApiChurchRepository implements ManagedChurchRepository {
  ApiChurchRepository(this.client);
  final ApiClient client;

  @override
  Future<List<Church>> getChurches() async =>
      (await client.get('/api/v1/churches') as List)
          .map(ApiModelMapper.church)
          .toList(growable: false);

  @override
  Future<ChurchDetail> detail(String churchId) async {
    final json = ApiModelMapper.asMap(
      await client.get('/api/v1/churches/$churchId'),
    );
    final church = ApiModelMapper.church(json);
    return ChurchDetail(
      church: church,
      profile: ChurchProfile(
        name: church.name,
        pastor: json['pastor'] as String?,
        phone: json['phone'] as String?,
        address: json['address'] as String?,
        introduction: json['introduction'] as String?,
      ),
      canCreate: json['can_create'] == true,
      canEdit: json['can_edit'] == true,
    );
  }

  @override
  Future<Church> save(
    String churchId,
    ChurchProfile profile, {
    required bool create,
  }) async {
    final path = '/api/v1/churches/$churchId';
    return ApiModelMapper.church(
      await client.request(
        create ? 'POST' : 'PUT',
        create ? '$path/registrations' : path,
        body: profile.toJson(),
      ),
    );
  }
}
