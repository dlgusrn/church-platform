part of 'app_state.dart';

class HomeSections {
  final errors = <String, String>{};
  final _requests = <String, int>{};
  List<VideoItem>? videos;
  bool videosPending = false;
  int _sequence = 0;

  final _pending = <String>{};
  bool loading(String section) => _pending.contains(section);

  void clear() {
    _pending.clear();
    errors.clear();
    _requests.clear();
    videos = null;
    videosPending = false;
  }

  Future<void> _read<T>(AppState app, String id, int generation, String section,
      Future<T> Function() fetch, void Function(T) apply) async {
    _pending.add(section);
    final request = _requests[section] = ++_sequence;
    bool current() => generation == app._homeLoadGeneration &&
        app.currentChurchMembership?.church.id == id &&
        _requests[section] == request;
    try {
      final result = await fetch();
      if (current()) {
        apply(result);
        errors.remove(section);
      }
    } catch (error) {
      if (current()) errors[section] = AppState._message(error);
    }
    if (_requests[section] == request) _pending.remove(section);
    if (current()) app._homeChanged();
  }

  Future<void> refreshNotices(AppState app, String id, int generation) =>
      _read(app, id, generation, 'notices',
          () => app.noticeRepository.page(id, offset: 0, limit: 3),
          (items) => app.homeNotices = items.take(3).toList());

  Future<void> _live(AppState app, String id, int generation, {bool combined = false}) {
    final source = app.homeRepository;
    if (source is IndependentHomeSections) {
      return _read<LiveBroadcast?>(app, id, generation, 'live',
          () => source.currentLive(id),
          (live) => app.homeContent = HomeContent(
            live: live,
            schedules: app.homeContent?.schedules ?? const [],
            recentVideos: const [],
          ));
    }
    return _read<HomeContent>(app, id, generation, 'live',
        () => source.getHomeContent(id, includeSchedules: combined),
        (content) => app.homeContent = HomeContent(
          live: content.live,
          schedules: combined ? content.schedules : app.homeContent?.schedules ?? const [],
          recentVideos: content.recentVideos,
        ));
  }

  Future<void> refreshVideos(AppState app) async {
    final id = app.activeMembership?.church.id;
    final repository = app.videoRepository;
    if (id == null || repository == null || !app.hasAny(videoNavigationPermissions)) return;
    videosPending = false;
    await _read<({List<VideoItem> items, bool pending})>(
      app, id, app._homeLoadGeneration, 'videos',
      () async => repository is ApiVideoRepository
          ? repository.recent(id)
          : (items: await repository.page(id, offset: 0, limit: 3), pending: false),
      (result) {
        videosPending = result.pending;
        videos = result.items.take(3).toList();
      },
    );
  }

  Future<void> refreshLive(AppState app) async {
    final id = app.currentChurchMembership?.church.id;
    // Pending requests are scoped to the current church and cleared on switch.
    if (id == null || loading('live')) return;
    await _live(app, id, app._homeLoadGeneration);
  }

  Future<void> load(AppState app, ChurchMembership membership, int generation) async {
    final id = membership.church.id;
    final separate = app.homeRepository is IndependentHomeSections;
    final repository = app.videoRepository;
    final tasks = <Future<void>>[
      _live(app, id, generation, combined: !separate),
      if (separate)
        _read(app, id, generation, 'schedules',
            () => app.homeRepository.getWorshipSchedules(id),
            (items) => app.homeContent = HomeContent(
              live: app.homeContent?.live,
              schedules: items,
              recentVideos: app.homeContent?.recentVideos ?? const [],
            )),
      if (app.has(AppPermission.noticeView)) refreshNotices(app, id, generation),
      if (repository != null) refreshVideos(app),
    ];
    app._homeChanged();
    await Future.wait(tasks);
  }
}
