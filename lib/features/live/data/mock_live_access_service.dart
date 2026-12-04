import 'live_access_service.dart';

class MockLiveAccessService implements LiveAccessService {
  static const demoPassword = '123456';
  final _passwords = <(String, String), String?>{};

  bool configure(
    String churchId,
    String liveId,
    String? password, {
    required bool remove,
    required bool creating,
  }) {
    final key = (churchId, liveId);
    if (remove || creating || password != null) {
      _passwords[key] = remove ? null : password;
    }
    return !_passwords.containsKey(key) || _passwords[key] != null;
  }

  @override
  LiveAccessGrant grantByPermission(String liveId) =>
      LiveAccessGrant(liveId: liveId, grantedAt: DateTime.now());
  @override
  Future<LiveAccessGrant?> verifyPassword({
    required String churchId,
    required String liveId,
    required String password,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 450));
    final key = (churchId, liveId);
    final expected = _passwords.containsKey(key)
        ? _passwords[key]
        : demoPassword;
    if (password != expected) return null;
    return LiveAccessGrant(liveId: liveId, grantedAt: DateTime.now());
  }
}
