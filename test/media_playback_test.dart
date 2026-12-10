import 'dart:async';

import 'package:church_app/app/app_scope.dart';
import 'package:church_app/app/app_state.dart';
import 'package:church_app/shared/models/user.dart';
import 'package:church_app/shared/widgets/media_playback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart'
    show VideoPlayerValue, VideoPlayerController;
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _State extends ChangeNotifier implements AppState {
  @override
  AppUser get currentUser =>
      const AppUser(id: 'u', name: 'n', loginId: 'l', memberships: []);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Platform extends VideoPlayerPlatform {
  final events = StreamController<VideoEvent>();
  bool playing = false;
  int opens = 0;
  Duration position = Duration.zero;
  @override
  Future<void> init() async {}
  @override
  Future<void> setMixWithOthers(bool mix) async {}
  @override
  Future<int> createWithOptions(VideoCreationOptions options) async {
    expect(options.videoPlayerOptions?.allowBackgroundPlayback, isTrue);
    expect(options.dataSource.httpHeaders['X-Playback-Token'], 'temporary');
    events.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(minutes: 2),
        size: const Size(640, 360),
      ),
    );
    return ++opens;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int id) => events.stream;
  @override
  Future<void> play(int id) async {
    playing = true;
  }

  @override
  Future<void> pause(int id) async {
    playing = false;
  }

  @override
  Future<void> setVolume(int id, double volume) async {}
  @override
  Future<void> setLooping(int id, bool loop) async {
    expect(loop, isFalse);
  }

  @override
  Future<void> setPlaybackSpeed(int id, double speed) async {}
  @override
  Future<void> seekTo(int id, Duration pos) async {
    position = pos;
  }

  @override
  Future<Duration> getPosition(int id) async => position;
  @override
  Future<void> dispose(int id) async {
    playing = false;
    await events.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('계정, 교회, 미디어 종류, 전체 경로에 따라 위치를 구분한다', () {
    expect({
      resumeKey('u', 'c', 'audio', 'a/x'),
      resumeKey('v', 'c', 'audio', 'a/x'),
      resumeKey('u', 'd', 'audio', 'a/x'),
      resumeKey('u', 'c', 'video', 'a/x'),
      resumeKey('u', 'c', 'audio', 'b/x'),
    }, hasLength(5));
  });
  for (final ms in [null, -1, 0, 120000, 130000]) {
    test('잘못됐거나 완료된 위치 $ms 는 처음부터', () {
      expect(resumePosition(ms, const Duration(minutes: 2)), Duration.zero);
    });
  }
  test('짧은 간격은 묶어서 저장하고 닫을 때 정확한 위치를 기록한다', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final b = PlaybackBookmark(prefs, 'item');
    const v = VideoPlayerValue(
      duration: Duration(minutes: 2),
      isInitialized: true,
      position: Duration(seconds: 30),
    );
    await b.save(v);
    final later = v.copyWith(position: const Duration(milliseconds: 31300));
    await b.save(later);
    expect(prefs.getInt('item'), 30000);
    await b.save(later, force: true);
    expect(prefs.getInt('item'), 31300);
    await b.save(later.copyWith(isCompleted: true));
    expect(prefs.containsKey('item'), isFalse);
  });
  for (final kind in ['video', 'audio']) {
    for (final complete in [false, true]) {
      testWidgets('$kind 이어듣기, 화면 잠금, 복귀, 종료 저장 (완료 $complete)', (t) async {
        final original = VideoPlayerPlatform.instance;
        final platform = _Platform();
        VideoPlayerPlatform.instance = platform;
        addTearDown(() => VideoPlayerPlatform.instance = original);
        final key = resumeKey('u', 'c', kind, 'nas/설교');
        SharedPreferences.setMockInitialValues({key: 42000});
        final prefs = await SharedPreferences.getInstance();
        final calls = <MethodCall>[];
        const channel = MethodChannel('church_app/playback');
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'fullscreen') return complete;
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        late VideoPlayerController controller;
        final state = _State();
        await t.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              home: MediaPlayback(
                church: 'c',
                file: 'nas/설교',
                kind: kind,
                title: '설교',
                source: () async => (
                  uri: Uri.parse('https://example.org/stream?request=123'),
                  headers: {'X-Playback-Token': 'temporary'},
                ),
                builder: (p, _) {
                  controller = p;
                  return const Text('ready');
                },
              ),
            ),
          ),
        );
        await t.pump();
        expect(find.text('ready'), findsOneWidget);
        expect(platform.position.inSeconds, 42);
        expect(platform.playing, isTrue);
        expect(calls.first.method, 'open');
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        expect(platform.playing, isTrue);
        final session = calls.first.arguments['session'] as int;
        Future<void> remote(
          String method, {
          int? id,
          int? ms,
          Map<String, Object> extra = const {},
        }) async {
          final message = channel.codec.encodeMethodCall(
            MethodCall(method, {
              'session': id ?? session,
              if (ms != null) 'ms': ms,
              ...extra,
            }),
          );
          await messenger.handlePlatformMessage(channel.name, message, null);
          await t.pump();
        }

        if (kind == 'video') {
          expect(await MediaPlayback.presentFullscreen(controller), complete);
          expect(calls.last.arguments['session'], session);
          await remote(
            'nativeState',
            ms: 47000,
            extra: {'playing': false, 'speed': 1.5, 'finished': true},
          );
          expect(platform.playing, isFalse);
          expect(controller.value.playbackSpeed, 1.5);
          expect(prefs.getInt(key), 47000);
          await remote(
            'nativeState',
            ms: 48000,
            extra: {'playing': true, 'speed': 1.25, 'finished': true},
          );
          expect(platform.playing, isTrue);
          await remote('speed', extra: {'speed': 1.75});
          expect(controller.value.playbackSpeed, 1.75);
        }
        await remote('pause', id: session - 1);
        expect(platform.playing, isTrue);
        await remote('pause');
        expect(platform.playing, isFalse);
        await remote('seek', ms: 52000);
        expect(platform.position.inSeconds, 52);
        await remote('play');
        expect(platform.playing, isTrue);
        platform.position = const Duration(milliseconds: 58345);
        await t.pump(const Duration(milliseconds: 300));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();
        expect(platform.playing, isTrue);
        if (complete) {
          platform.events.add(VideoEvent(eventType: VideoEventType.completed));
          await t.pump();
          expect(platform.playing, isFalse);
        }
        await t.pumpWidget(const SizedBox());
        await t.pump();
        expect(platform.opens, 1);
        expect(calls.last.method, 'close');
        expect(prefs.getInt(key), complete ? null : 58345);
        state.dispose();
      });
    }
  }
}
