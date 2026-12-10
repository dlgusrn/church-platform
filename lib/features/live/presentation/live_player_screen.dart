import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';

import '../../video/presentation/video_screen.dart';
import '../../home/domain/home_models.dart';
import '../data/live_access_service.dart';
import '../domain/live_video_id.dart';

export '../domain/live_video_id.dart';

class LivePlayerScreen extends StatefulWidget {
  const LivePlayerScreen._({required this.live, required this.grant});
  final LiveBroadcast live;
  final LiveAccessGrant grant;

  static Future<void> open(
    BuildContext context, {
    required LiveBroadcast live,
    required LiveAccessGrant grant,
    bool replace = false,
  }) {
    if (grant.liveId != live.id) return Future.value();
    final route = MaterialPageRoute<void>(
      builder: (_) => LivePlayerScreen._(live: live, grant: grant),
    );
    return replace
        ? Navigator.of(context).pushReplacement(route)
        : Navigator.of(context).push(route);
  }

  @override
  State<LivePlayerScreen> createState() => _LivePlayerScreenState();
}

class _LivePlayerScreenState extends State<LivePlayerScreen>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _checking = false;
  bool _reporting = false;
  bool _failed = false;
  String? _finished;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  void _start() {
    _timer?.cancel();
    if (_finished != null) return;
    _timer = Timer.periodic(livePollInterval, (_) => _check());
    _check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _timer?.cancel();
    }
  }

  Future<void> _report(LivePresenceReporter reporter) async {
    final revision = widget.live.streamRevision;
    if (_reporting || revision == null) return;
    _reporting = true;
    try {
      await reporter.reportPresence(widget.live.churchId, widget.grant, revision);
    } catch (_) {
      // A failed presence update must not interrupt playback. Retry next poll.
    } finally {
      _reporting = false;
    }
  }

  Future<void> _check() async {
    if (_checking || _finished != null) return;
    final state = AppScope.of(context);
    final live = widget.live;
    _checking = true;
    try {
      final content = await state.homeRepository.getHomeContent(
        live.churchId,
        includeSchedules: false,
      );
      if (!mounted) return;
      final current = content.live;
      String? message;
      if (current == null || !current.isLive) {
        message = '생방송이 종료되었습니다.';
      } else if (current.id != live.id ||
          current.churchId != live.churchId ||
          current.startedAt != live.startedAt ||
          (live.streamRevision != null && current.streamRevision != live.streamRevision) ||
          (current.youtubeUrl.isNotEmpty &&
              liveVideoId(current.youtubeUrl) !=
                  liveVideoId(widget.grant.youtubeUrl ?? live.youtubeUrl))) {
        message = '방송이 변경되었습니다. 다시 입장해주세요.';
      }
      final reporter = state.liveAccessService;
      if (message == null && _timer?.isActive == true &&
          ModalRoute.of(context)?.isCurrent == true &&
          reporter is LivePresenceReporter) {
        unawaited(_report(reporter as LivePresenceReporter));
      }
      if (_failed || message != null) {
        setState(() {
          _failed = false;
          _finished = message;
        });
      }
      if (message != null) {
        _timer?.cancel();
        if (state.activeMembership?.church.id == live.churchId) {
          unawaited(state.refreshLive());
        }
      }
    } catch (_) {
      if (mounted && !_failed) setState(() => _failed = true);
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.live;
    final grant = widget.grant;
    final videoId = liveVideoId(grant.youtubeUrl ?? live.youtubeUrl);
    return Scaffold(
      backgroundColor: const Color(0xFF101514),
      appBar: AppBar(
        backgroundColor: const Color(0xFF101514),
        foregroundColor: Colors.white,
        title: const Text(
          'LIVE',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: ListView(
          children: [
            if (_finished != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Text(
                      _finished!,
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('돌아가기'),
                    ),
                  ],
                ),
              )
            else if (videoId != null)
              YouTubePreview(videoId: videoId)
            else
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  '방송 주소를 확인해주세요.',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            if (_failed)
              TextButton.icon(
                onPressed: _check,
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text(
                  '방송 상태 확인 실패 · 다시 확인',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    live.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
