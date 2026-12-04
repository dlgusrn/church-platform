import '../../../core/network/api_client.dart';
import 'live_access_service.dart';

class ApiLiveAccessService implements LiveAccessService {
  const ApiLiveAccessService(this.client);
  final ApiClient client;

  @override
  LiveAccessGrant grantByPermission(String liveId) =>
      LiveAccessGrant(liveId: liveId, grantedAt: DateTime.now());

  @override
  Future<LiveAccessGrant?> verifyPassword({
    required String churchId,
    required String liveId,
    required String password,
  }) async {
    final result = await client.post(
      '/api/v1/churches/$churchId/live-broadcasts/$liveId/enter',
      body: {'password': password},
    );
    return LiveAccessGrant(
      liveId: liveId,
      grantedAt: DateTime.now(),
      youtubeUrl: result['youtube_url'] as String,
    );
  }
}
