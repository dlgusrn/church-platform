import 'app_permission.dart';
import 'app_role.dart';

abstract interface class RoleRepository {
  Future<List<AppRole>> getRoles(String churchId);
}

abstract interface class ManagedRoleRepository implements RoleRepository {
  Future<void> saveRole(
    String churchId,
    String? id,
    String name,
    Set<AppPermission> permissions,
  );
  Future<void> deleteRole(String churchId, String id);
}
