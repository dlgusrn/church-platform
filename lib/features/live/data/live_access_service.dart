class LiveAccessGrant {
  const LiveAccessGrant({
    required this.liveId,
    required this.grantedAt,
    this.youtubeUrl,
  });
  final String? youtubeUrl;
  final String liveId;
  final DateTime grantedAt;
}

abstract interface class LiveAccessService {
  Future<LiveAccessGrant?> verifyPassword({
    required String churchId,
    required String liveId,
    required String password,
  });
  Future<bool> hasPassword(String churchId);
  Future<bool> setPassword(String churchId, String? password);
}
