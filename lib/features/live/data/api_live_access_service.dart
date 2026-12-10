import '../../../core/network/api_client.dart';
import 'live_access_service.dart';

class ApiLiveAccessService implements LiveAccessService, LivePresenceReporter {
  const ApiLiveAccessService(this.client);
  final ApiClient client;

  @override
  Future<void> reportPresence(String churchId, LiveAccessGrant grant, String revision) async {
    await client.post(
      '/api/v1/churches/$churchId/live-broadcasts/${grant.liveId}/presence',
      body: {'stream_revision': revision, 'proof': grant.proof},
    );
  }

  @override
  Future<bool> hasPassword(String churchId) async {
    final result = await client.get(
      '/api/v1/churches/$churchId/live-broadcasts/password',
    );
    return result['has_entry_password'] as bool;
  }

  @override
  Future<bool> setPassword(String churchId, String? password) async {
    final result = await client.patch(
      '/api/v1/churches/$churchId/live-broadcasts/password',
      body: {'password': password},
    );
    return result['has_entry_password'] as bool;
  }

  @override
  Future<LiveAccessGrant?> verifyPassword({
    required String churchId,
    required String liveId,
    required String password,
  }) async {
    final result = await client.post(
      '/api/v1/churches/$churchId/live-broadcasts/$liveId/enter?with_presence=true',
      body: {'password': password},
    );
    return LiveAccessGrant(
      liveId: liveId,
      grantedAt: DateTime.now(),
      proof: result['proof'] as String?,
      youtubeUrl: result['youtube_url'] as String,
    );
  }
}
