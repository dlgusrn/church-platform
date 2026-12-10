import 'live_access_service.dart';

class MockLiveAccessService implements LiveAccessService {
  final _passwords = <String, String>{};

  @override
  Future<bool> hasPassword(String churchId) async =>
      _passwords.containsKey(churchId);

  @override
  Future<bool> setPassword(String churchId, String? password) async {
    if (password == null) {
      _passwords.remove(churchId);
    } else {
      _passwords[churchId] = password;
    }
    return hasPassword(churchId);
  }

  @override
  Future<LiveAccessGrant?> verifyPassword({
    required String churchId,
    required String liveId,
    required String password,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 450));
    final expected = _passwords[churchId];
    if (password != expected) return null;
    return LiveAccessGrant(liveId: liveId, grantedAt: DateTime.now());
  }
}
