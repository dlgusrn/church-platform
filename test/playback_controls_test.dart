import 'package:church_app/shared/widgets/playback_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

class Stub extends ValueNotifier<VideoPlayerValue>
    implements VideoPlayerController {
  @override
  Future<void> dispose() async {
    super.dispose();
  }

  Stub()
    : super(
        const VideoPlayerValue(
          duration: Duration(minutes: 1),
          isInitialized: true,
        ),
      );
  @override
  Future<void> seekTo(Duration p) async {
    value = value.copyWith(position: p);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    value = value.copyWith(playbackSpeed: speed);
  }

  @override
  Future<void> play() async {
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final ratio in [16 / 9, 4 / 3, 9 / 16]) {
    testWidgets('일반 재생은 원본 비율 유지, 조작 버튼은 영상 아래 ($ratio)', (t) async {
      final c = Stub();
      var opened = false;
      const picture = Key('picture');
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: SingleChildScrollView(
                child: PlaybackControls(
                  controller: c,
                  onFullscreen: () => opened = true,
                  inlineVideo: AspectRatio(
                    aspectRatio: ratio,
                    child: const ColoredBox(key: picture, color: Colors.black),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final frame = t.getRect(find.byKey(picture));
      expect(frame.top, 0);
      expect(frame.width, 360);
      expect(frame.height, closeTo(360 / ratio, 0.01));
      expect(
        t.getTopLeft(find.byType(Slider)).dy,
        greaterThanOrEqualTo(frame.bottom),
      );
      await t.tapAt(const Offset(300, 80));
      await t.pump(const Duration(milliseconds: 80));
      await t.tapAt(const Offset(300, 80));
      await t.pumpAndSettle();
      expect(c.value.position.inSeconds, 10);
      await c.play();
      await t.pump(const Duration(seconds: 4));
      final button = find.byTooltip('전체 화면');
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      expect(opened, isTrue);
      await t.pumpWidget(const SizedBox());
      await c.dispose();
    });
  }

  for (final video in [true, false]) {
    testWidgets(video ? '영상 조작' : '음성 조작', (t) async {
      final c = Stub();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: c,
              builder: (_, v, child) => PlaybackControls(
                controller: c,
                onFullscreen: video ? () {} : null,
                fullscreen: video,
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await t.tap(find.byTooltip(label));
        await t.pumpAndSettle();
      }

      await tap('10초 뒤로');
      expect(c.value.position, Duration.zero);
      await tap('10초 앞으로');
      expect(c.value.position.inSeconds, 10);
      await c.seekTo(const Duration(seconds: 58));
      await tap('10초 앞으로');
      expect(c.value.position.inSeconds, 60);
      await tap('재생 속도');
      await t.tap(find.text('1.5배속'));
      await t.pumpAndSettle();
      expect(c.value.playbackSpeed, 1.5);
      await tap('재생');
      expect(c.value.isPlaying, isTrue);
      await tap('일시 정지');
      expect(c.value.isPlaying, isFalse);
      await tap('재생');
      await t.pump(const Duration(seconds: 4));
      expect(find.byTooltip('일시 정지'), video ? findsNothing : findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await c.dispose();
    });
  }
}
