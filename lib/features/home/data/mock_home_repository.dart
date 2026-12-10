import '../../live/data/mock_live_access_service.dart';
import '../domain/home_models.dart';
import 'home_repository.dart';

class MockHomeRepository implements HomeRepository {
  final liveAccess = MockLiveAccessService();
  final Map<String, List<WorshipSchedule>> _schedules = {};
  final Map<String, List<LiveBroadcast>> _broadcasts = {};

  List<WorshipSchedule> _churchSchedules(String churchId) =>
      _schedules.putIfAbsent(churchId, () => [_fixtureSchedule(churchId)]);

  List<LiveBroadcast> _churchBroadcasts(String churchId) =>
      _broadcasts.putIfAbsent(
        churchId,
        () => [
          LiveBroadcast(
            id: 'live-$churchId',
            churchId: churchId,
            worshipType: LiveWorshipType.special,
            broadcastDate: DateTime.now(),
            displayTitle: '개발 테스트 생방송',
            youtubeUrl: 'https://youtu.be/mock-youtube-id',
            status: LiveBroadcastStatus.live,
          ),
        ],
      );

  @override
  Future<HomeContent> getHomeContent(
    String churchId, {
    bool includeSchedules = true,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final current = _churchBroadcasts(churchId)
        .where((item) => item.status == LiveBroadcastStatus.live)
        .firstOrNull;
    return HomeContent(
      live: current == null
          ? null
          : LiveBroadcast(
              id: current.id,
              churchId: current.churchId,
              displayTitle: current.displayTitle,
              youtubeUrl: current.youtubeUrl,
              status: current.status,
              broadcastDate: current.broadcastDate,
              worshipType: current.worshipType,
              customWorshipName: current.customWorshipName,
              titleOverride: current.titleOverride,
              startedAt: current.startedAt,
              endedAt: current.endedAt,
              hasEntryPassword: await liveAccess.hasPassword(churchId),
            ),
      schedules: includeSchedules
          ? _churchSchedules(churchId).where((item) => item.isActive).toList()
          : const [],
      recentVideos: const [],
    );
  }

  @override
  Future<List<WorshipSchedule>> getWorshipSchedules(
    String churchId, {
    bool includeInactive = false,
  }) async =>
      _churchSchedules(churchId)
          .where((item) => includeInactive || item.isActive)
          .toList(growable: false);

  @override
  Future<WorshipSchedule> createWorshipSchedule(
    String churchId,
    WorshipScheduleDraft draft,
  ) async {
    final item = _fromDraft(
      id: 'schedule-${DateTime.now().microsecondsSinceEpoch}',
      churchId: churchId,
      draft: draft,
    );
    _churchSchedules(churchId).add(item);
    return item;
  }

  @override
  Future<WorshipSchedule> updateWorshipSchedule(
    String churchId,
    String scheduleId,
    WorshipScheduleDraft draft,
  ) async {
    final items = _churchSchedules(churchId);
    final index = items.indexWhere((item) => item.id == scheduleId);
    final updated = _fromDraft(
      id: scheduleId,
      churchId: churchId,
      draft: draft,
    );
    items[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteWorshipSchedule(String churchId, String scheduleId) async {
    _churchSchedules(churchId).removeWhere((item) => item.id == scheduleId);
  }

  @override
  Future<List<LiveBroadcast>> getLiveBroadcasts(String churchId) async =>
      List.unmodifiable(_churchBroadcasts(churchId));

  @override
  Future<LiveBroadcast> createLiveBroadcast(
    String churchId,
    LiveBroadcastDraft draft,
  ) async {
    _checkLive(churchId, draft);
    final item = _liveFromDraft(
      id: 'live-${_churchBroadcasts(churchId).length + 1}',
      churchId: churchId,
      draft: draft,
    );
    _churchBroadcasts(churchId).add(item);
    return item;
  }

  @override
  Future<LiveBroadcast> setLiveStatus(
    String churchId,
    String broadcastId,
    LiveBroadcastStatus status,
  ) async {
    final item = _churchBroadcasts(churchId).firstWhere((b) => b.id == broadcastId);
    return updateLiveBroadcast(churchId, broadcastId, LiveBroadcastDraft(
      worshipType: item.worshipType,
      customWorshipName: item.customWorshipName,
      broadcastDate: item.broadcastDate,
      titleOverride: item.titleOverride,
      youtubeUrl: item.youtubeUrl,
      status: status,
    ));
  }

  @override
  Future<LiveBroadcast> updateLiveBroadcast(
    String churchId,
    String broadcastId,
    LiveBroadcastDraft draft,
  ) async {
    final items = _churchBroadcasts(churchId);
    final index = items.indexWhere((item) => item.id == broadcastId);
    _checkLive(churchId, draft, broadcastId);
    final updated = _liveFromDraft(
      id: broadcastId,
      churchId: churchId,
      draft: draft,
    );
    items[index] = updated;
    return updated;
  }

  void _checkLive(String churchId, LiveBroadcastDraft draft, [String? id]) {
    if (draft.status == LiveBroadcastStatus.live &&
        _churchBroadcasts(churchId).any(
          (item) => item.id != id && item.status == LiveBroadcastStatus.live,
        )) {
      throw const HomeDataException('이미 방송 중인 예배가 있습니다. 기존 방송을 먼저 종료해주세요.');
    }
  }

  WorshipSchedule _fixtureSchedule(String churchId) => WorshipSchedule(
    id: 'schedule-$churchId',
    churchId: churchId,
    title: '개발 테스트 예배',
    dayLabel: '개발용',
    time: '19:00:00',
    displayOrder: 0,
    isActive: true,
  );

  static WorshipSchedule _fromDraft({
    required String id,
    required String churchId,
    required WorshipScheduleDraft draft,
  }) => WorshipSchedule(
    id: id,
    churchId: churchId,
    title: draft.title,
    dayLabel: draft.dayLabel,
    time: draft.time,
    displayOrder: draft.displayOrder,
    isActive: draft.isActive,
  );

  LiveBroadcast _liveFromDraft({
    required String id,
    required String churchId,
    required LiveBroadcastDraft draft,
  }) {
    final title = draft.titleOverride?.trim().isNotEmpty == true
        ? draft.titleOverride!.trim()
        : draft.customWorshipName ?? draft.worshipType.label;
    return LiveBroadcast(
      id: id,
      churchId: churchId,
      worshipType: draft.worshipType,
      customWorshipName: draft.customWorshipName,
      broadcastDate: draft.broadcastDate,
      titleOverride: draft.titleOverride,
      displayTitle: title,
      youtubeUrl: draft.youtubeUrl,
      status: draft.status,
    );
  }
}
