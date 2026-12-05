import '../audio_repository.dart';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

String audioTime(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.inHours > 0 ? '${d.inHours}:' : ''}${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

class AudioPlayer extends StatefulWidget {
  const AudioPlayer({super.key, required this.source});
  final Future<AudioSource> Function() source;
  @override
  State<AudioPlayer> createState() => _PlayerState();
}

class _PlayerState extends State<AudioPlayer> {
  VideoPlayerController? player;
  bool failed = false, ready = false;
  double? dragging;
  @override
  void initState() {
    super.initState();
    start();
  }

  Future<void> start() async {
    final old = player;
    player = null;
    setState(() {
      failed = false;
      ready = false;
      dragging = null;
    });
    await old?.dispose();
    if (!mounted) return;
    try {
      final source = await widget.source();
      if (!mounted) return;
      final controller = VideoPlayerController.networkUrl(
        source.uri,
        httpHeaders: source.headers,
      );
      player = controller;
      await controller.initialize().timeout(const Duration(seconds: 20));
      if (!mounted || player != controller) return;
      await controller.play();
      if (mounted && player == controller) setState(() => ready = true);
    } catch (_) {
      fail();
    }
  }

  void fail() {
    if (!mounted) return;
    player?.dispose();
    player = null;
    setState(() => failed = true);
  }

  Future<void> control(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      fail();
    }
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget retry() =>
        TextButton(onPressed: start, child: const Text('재생할 수 없습니다. 다시 시도'));
    if (failed) return retry();
    final controller = player;
    if (!ready || controller == null) return const LinearProgressIndicator();
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        if (value.hasError) return retry();
        final end = value.duration.inMilliseconds.toDouble();
        final position = (dragging ?? value.position.inMilliseconds.toDouble())
            .clamp(0.0, end)
            .toDouble();
        return Column(
          children: [
            if (value.isBuffering) const LinearProgressIndicator(),
            Row(
              children: [
                IconButton(
                  tooltip: value.isPlaying ? '일시 정지' : '재생',
                  icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                  onPressed: () => control(() async {
                    if (value.isPlaying) return controller.pause();
                    if (value.isCompleted)
                      await controller.seekTo(Duration.zero);
                    if (mounted) await controller.play();
                  }),
                ),
                Expanded(
                  child: Slider(
                    value: position,
                    max: end,
                    onChanged: end == 0
                        ? null
                        : (v) => setState(() => dragging = v),
                    onChangeEnd: (v) async {
                      await control(
                        () => controller.seekTo(
                          Duration(milliseconds: v.round()),
                        ),
                      );
                      if (mounted) setState(() => dragging = null);
                    },
                  ),
                ),
                Text(
                  '${audioTime(Duration(milliseconds: position.round()))} / ${audioTime(value.duration)}',
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
