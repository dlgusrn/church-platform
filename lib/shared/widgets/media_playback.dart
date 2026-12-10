import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../../app/app_scope.dart';

typedef PlaybackSource =
    Future<({Uri uri, Map<String, String> headers})> Function();

String resumeKey(String user, String church, String kind, String file) =>
    'playback.v1.${jsonEncode([user, church, kind, file])}';

Duration resumePosition(int? saved, Duration duration) =>
    saved != null && saved > 0 && saved < duration.inMilliseconds
    ? Duration(milliseconds: saved)
    : Duration.zero;

/// One bookmark per file. Never persist a playback URL or authentication header.
class PlaybackBookmark {
  PlaybackBookmark(this.preferences, this.key);
  final SharedPreferences preferences;
  final String key;
  int? last;
  Duration restore(Duration duration) =>
      resumePosition(preferences.getInt(key), duration);

  Future<void> save(VideoPlayerValue value, {bool force = false}) async {
    if (!value.isInitialized ||
        value.hasError ||
        value.duration <= Duration.zero)
      return;
    final ms = value.isCompleted || value.position >= value.duration
        ? 0
        : value.position.inMilliseconds;
    if (ms == last ||
        (!force && ms > 0 && last != null && (ms - last!).abs() < 3000))
      return;
    last = ms;
    try {
      if (ms <= 0) {
        if (preferences.containsKey(key)) await preferences.remove(key);
      } else {
        await preferences.setInt(key, ms);
      }
    } catch (_) {
      last = null;
    }
  }
}

class MediaPlayback extends StatefulWidget {
  const MediaPlayback({
    super.key,
    required this.kind,
    required this.church,
    required this.file,
    required this.title,
    required this.source,
    required this.builder,
  });
  final String kind, church, file, title;
  final PlaybackSource source;
  final Widget Function(VideoPlayerController controller, VoidCallback retry)
  builder;

  static int? sessionFor(VideoPlayerController controller) =>
      identical(_MediaPlaybackState.current, controller)
      ? _MediaPlaybackState.active
      : null;

  static Future<bool> presentFullscreen(
    VideoPlayerController controller,
  ) async {
    final id = sessionFor(controller);
    if (id == null) return false;
    try {
      return await _MediaPlaybackState.channel.invokeMethod<bool>(
            'fullscreen',
            {'session': id, 'speed': controller.value.playbackSpeed},
          ) ==
          true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  State<MediaPlayback> createState() => _MediaPlaybackState();
}

class _MediaPlaybackState extends State<MediaPlayback>
    with WidgetsBindingObserver {
  static const channel = MethodChannel('church_app/playback');
  static int serial = 0;
  static int? active;
  static VideoPlayerController? current;
  int session = 0;
  VideoPlayerController? player;
  PlaybackBookmark? bookmark;
  bool started = false, ready = false, failed = false;
  (bool, int, double)? reported;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!started) {
      started = true;
      WidgetsBinding.instance.addObserver(this);
      unawaited(load());
    }
  }

  Future<void> native(
    String method, [
    Map<String, Object> args = const {},
  ]) async {
    try {
      await channel.invokeMethod<void>(method, {'session': session, ...args});
    } on MissingPluginException {
      // Platforms without native media controls still support foreground playback.
    } on PlatformException catch (e) {
      debugPrint('Playback platform: ${e.code}');
    }
  }

  Future<void> remote(MethodCall call) async {
    final p = player;
    if (p == null || !ready || call.arguments['session'] != session) return;
    switch (call.method) {
      case 'speed':
        await p.setPlaybackSpeed((call.arguments['speed'] as num).toDouble());
      case 'nativeState':
        // AVKit changes the same player directly. Mirror paused seeks too.
        final v = p.value;
        if (!v.isInitialized || v.hasError) return;
        final ms = (call.arguments['ms'] as int).clamp(
          0,
          v.duration.inMilliseconds,
        );
        final playing = call.arguments['playing'] == true;
        final speed = (call.arguments['speed'] as num).toDouble();
        p.value = v.copyWith(
          position: Duration(milliseconds: ms),
          isCompleted: ms == v.duration.inMilliseconds,
          isPlaying: playing,
          playbackSpeed: speed,
        );
        if (call.arguments['finished'] == true) {
          // Restore the plugin's position timer and play intent after native controls.
          if (playing) {
            await p.play();
          } else {
            await p.pause();
          }
        }
      case 'play':
        await p.play();
      case 'toggle':
        p.value.isPlaying ? await p.pause() : await p.play();
      case 'pause':
        await p.pause();
      case 'seek':
        await p.seekTo(Duration(milliseconds: call.arguments['ms'] as int));
    }
  }

  void changed() {
    final v = player!.value;
    final interval = widget.kind == 'video' ? 1 : 5;
    final state = (
      v.isPlaying,
      v.position.inSeconds ~/ interval,
      v.playbackSpeed,
    );
    unawaited(
      bookmark?.save(v, force: reported?.$1 != v.isPlaying || !v.isPlaying),
    );
    if (reported == state) return;
    reported = state;
    unawaited(
      native('update', {
        'playing': v.isPlaying && !v.hasError,
        'ms': v.position.inMilliseconds,
        'speed': v.playbackSpeed,
      }),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (player != null) unawaited(bookmark?.save(player!.value, force: true));
  }

  Future<void> release() async {
    final p = player;
    player = null;
    ready = false;
    reported = null;
    if (p == null) return;
    p.removeListener(changed);
    unawaited(bookmark?.save(p.value, force: true));
    bookmark = null;
    if (active == session) {
      active = null;
      current = null;
      channel.setMethodCallHandler(null);
      unawaited(native('close'));
    }
    await p.dispose();
  }

  Future<void> load() async {
    final user = AppScope.of(context).currentUser?.id;
    final request = ++serial;
    if (failed || ready)
      setState(() {
        failed = false;
        ready = false;
      });
    await release();
    if (!mounted) return;
    session = request;
    try {
      final source = await widget.source();
      if (!mounted || session != request) return;
      final p = VideoPlayerController.networkUrl(
        source.uri,
        httpHeaders: source.headers,
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
      );
      player = p;
      await p.initialize().timeout(const Duration(seconds: 30));
      if (!mounted || player != p) return;
      if (user != null) {
        try {
          final prefs = await SharedPreferences.getInstance();
          if (!mounted || player != p) return;
          bookmark = PlaybackBookmark(
            prefs,
            resumeKey(user, widget.church, widget.kind, widget.file),
          );
          final position = bookmark!.restore(p.value.duration);
          if (position > Duration.zero) await p.seekTo(position);
        } catch (_) {
          bookmark = null;
        }
      }
      if (!mounted || player != p) return;
      active = request;
      current = p;
      channel.setMethodCallHandler(remote);
      await native('open', {
        'title': widget.title,
        'url': source.uri.toString(),
        'duration': p.value.duration.inMilliseconds,
      });
      if (!mounted || player != p) return;
      p.addListener(changed);
      setState(() => ready = true);
      await p.play();
    } catch (_) {
      if (!mounted || session != request) return;
      setState(() => failed = true);
      await release();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (failed)
      return Center(
        child: TextButton(onPressed: load, child: const Text('재생을 다시 시도')),
      );
    if (!ready) return const Center(child: CircularProgressIndicator());
    return widget.builder(player!, load);
  }
}
