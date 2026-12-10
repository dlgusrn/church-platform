import 'app_permission.dart';
import '../network/api_client.dart';
import '../network/api_model_mapper.dart';
import 'app_role.dart';
import 'role_repository.dart';

class ApiRoleRepository implements ManagedRoleRepository {
  ApiRoleRepository(this.client);
  final ApiClient client;

  @override
  Future<List<AppRole>> getRoles(String churchId) async =>
      (await client.get('/api/v1/churches/$churchId/roles') as List)
          .map(ApiModelMapper.role)
          .toList(growable: false);

  @override
  Future<void> saveRole(
    String churchId,
    String? id,
    String name,
    Set<AppPermission> permissions,
  ) async {
    final path = '/api/v1/churches/$churchId/roles';
    await client.request(
      id == null ? 'POST' : 'PUT',
      id == null ? path : '$path/$id',
      body: {
        'name': name,
        'permissions': permissions.map((p) => p.code).toList()..sort(),
      },
    );
  }

  @override
  Future<void> deleteRole(String churchId, String id) async {
    await client.delete('/api/v1/churches/$churchId/roles/$id');
  }
}
