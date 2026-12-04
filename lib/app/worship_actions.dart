part of 'app_state.dart';

mixin _WorshipActions {
  ChurchMembership? get activeMembership;
  HomeRepository get homeRepository;
  bool has(AppPermission permission);
  Future<void> reloadHome();

  Future<List<WorshipSchedule>> loadManagedWorshipSchedules() async {
    final churchId = activeMembership?.church.id;
    if (churchId == null || !has(AppPermission.scheduleManage)) return const [];
    return homeRepository.getWorshipSchedules(churchId, includeInactive: true);
  }

  Future<WorshipSchedule> saveWorshipSchedule(
    WorshipScheduleDraft draft, {
    String? scheduleId,
  }) async {
    final churchId = activeMembership!.church.id;
    final result = scheduleId == null
        ? await homeRepository.createWorshipSchedule(churchId, draft)
        : await homeRepository.updateWorshipSchedule(
            churchId,
            scheduleId,
            draft,
          );
    await reloadHome();
    return result;
  }

  Future<List<LiveBroadcast>> loadManagedLiveBroadcasts() async {
    final churchId = activeMembership?.church.id;
    if (churchId == null || !has(AppPermission.liveManage)) return const [];
    return homeRepository.getLiveBroadcasts(churchId);
  }

  Future<LiveBroadcast> saveLiveBroadcast(
    LiveBroadcastDraft draft, {
    String? broadcastId,
  }) async {
    final churchId = activeMembership!.church.id;
    final result = broadcastId == null
        ? await homeRepository.createLiveBroadcast(churchId, draft)
        : await homeRepository.updateLiveBroadcast(
            churchId,
            broadcastId,
            draft,
          );
    await reloadHome();
    return result;
  }
}
