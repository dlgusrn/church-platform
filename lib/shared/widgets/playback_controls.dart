import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

String playbackTime(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.inHours > 0 ? '${d.inHours}:' : ''}${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

class PlaybackControls extends StatefulWidget {
  const PlaybackControls({
    super.key,
    required this.controller,
    this.onFullscreen,
    this.fullscreen = false,
    this.inlineVideo,
  });
  final VideoPlayerController controller;
  final VoidCallback? onFullscreen;
  final bool fullscreen;
  final Widget? inlineVideo;

  @override
  State<PlaybackControls> createState() => _ControlsState();
}

class _ControlsState extends State<PlaybackControls> {
  Timer? timer;
  int direction = 10;
  double? dragging;
  bool visible = true;
  bool choosingSpeed = false;
  VideoPlayerController get player => widget.controller;
  bool get video => widget.onFullscreen != null;

  @override
  void initState() {
    super.initState();
    player.addListener(scheduleHide);
    scheduleHide();
  }

  void scheduleHide() {
    if (!video || widget.inlineVideo != null) return;
    if (!player.value.isPlaying || dragging != null || choosingSpeed) {
      timer?.cancel();
      timer = null;
      if (!visible && mounted) setState(() => visible = true);
    } else if (visible) {
      timer ??= Timer(const Duration(seconds: 3), () {
        timer = null;
        if (mounted && !MediaQuery.accessibleNavigationOf(context)) {
          setState(() => visible = false);
        }
      });
    }
  }

  void interact() {
    timer?.cancel();
    timer = null;
    scheduleHide();
  }

  @override
  void dispose() {
    timer?.cancel();
    player.removeListener(scheduleHide);
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    interact();
    try {
      await action();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('재생 조작에 실패했습니다. 다시 시도해주세요.')),
        );
    }
  }

  Future<void> skip(int seconds) {
    final v = player.value;
    final ms = (v.position.inMilliseconds + seconds * 1000).clamp(
      0,
      v.duration.inMilliseconds,
    );
    return player.seekTo(Duration(milliseconds: ms));
  }

  Future<void> toggle() async {
    if (player.value.isPlaying) return player.pause();
    if (player.value.isCompleted) await player.seekTo(Duration.zero);
    if (mounted) await player.play();
  }

  @override
  Widget build(BuildContext context) {
    final v = player.value;
    final end = v.duration.inMilliseconds.toDouble();
    final position = (dragging ?? v.position.inMilliseconds.toDouble())
        .clamp(0.0, end)
        .toDouble();
    final overlay = video && widget.inlineVideo == null;
    final color = overlay
        ? Colors.white
        : Theme.of(context).colorScheme.onSurface;
    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(
              playbackTime(Duration(milliseconds: position.round())),
              style: TextStyle(color: color, fontSize: 12),
            ),
            Expanded(
              child: Slider(
                value: position,
                max: end,
                activeColor: overlay ? Colors.lightBlueAccent : null,
                onChanged: end == 0
                    ? null
                    : (p) {
                        setState(() => dragging = p);
                        interact();
                      },
                onChangeEnd: (p) {
                  setState(() => dragging = null);
                  run(() => player.seekTo(Duration(milliseconds: p.round())));
                },
              ),
            ),
            Text(
              playbackTime(v.duration),
              style: TextStyle(color: color, fontSize: 12),
            ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            PopupMenuButton<double>(
              tooltip: '재생 속도',
              initialValue: v.playbackSpeed,
              onOpened: () {
                choosingSpeed = true;
                interact();
              },
              onCanceled: () {
                choosingSpeed = false;
                interact();
              },
              onSelected: (speed) {
                choosingSpeed = false;
                run(() => player.setPlaybackSpeed(speed));
              },
              itemBuilder: (_) => [
                for (final speed in const [
                  0.5,
                  0.75,
                  1.0,
                  1.25,
                  1.5,
                  1.75,
                  2.0,
                ])
                  PopupMenuItem(value: speed, child: Text('$speed배속')),
              ],
              child: SizedBox(
                width: 52,
                height: 48,
                child: Center(
                  child: Text(
                    '${v.playbackSpeed}×',
                    style: TextStyle(color: color),
                  ),
                ),
              ),
            ),
            IconButton(
              color: color,
              tooltip: '10초 뒤로',
              icon: const Icon(Icons.replay_10),
              onPressed: () => run(() => skip(-10)),
            ),
            IconButton(
              color: color,
              tooltip: v.isPlaying ? '일시 정지' : '재생',
              iconSize: 34,
              icon: Icon(
                v.isPlaying
                    ? Icons.pause_circle_filled
                    : Icons.play_circle_fill,
              ),
              onPressed: () => run(toggle),
            ),
            IconButton(
              color: color,
              tooltip: '10초 앞으로',
              icon: const Icon(Icons.forward_10),
              onPressed: () => run(() => skip(10)),
            ),
            if (video)
              IconButton(
                color: color,
                tooltip: widget.fullscreen ? '전체 화면 닫기' : '전체 화면',
                icon: Icon(
                  widget.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                ),
                onPressed: widget.onFullscreen,
              )
            else
              const SizedBox(width: 52),
          ],
        ),
      ],
    );
    if (!video)
      return Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.graphic_eq_rounded, size: 72),
              const SizedBox(height: 24),
              if (v.isBuffering) const LinearProgressIndicator(),
              controls,
            ],
          ),
        ),
      );
    final surface = Stack(
      children: [
        if (widget.inlineVideo != null) widget.inlineVideo!,
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: overlay
                ? () {
                    setState(() => visible = !visible);
                    interact();
                  }
                : () => run(toggle),
            onDoubleTapDown: (d) {
              direction = d.localPosition.dx < context.size!.width / 2
                  ? -10
                  : 10;
            },
            onDoubleTap: () => run(() => skip(direction)),
          ),
        ),
        if (v.isBuffering)
          const Positioned.fill(
            child: IgnorePointer(
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
        if (overlay && visible)
          Align(
            alignment: Alignment.bottomCenter,
            child: Material(
              color: const Color(0xA6000000),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: controls,
                ),
              ),
            ),
          ),
      ],
    );
    if (overlay) return surface;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [surface, controls],
    );
  }
}
