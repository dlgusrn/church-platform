import '../../../shared/widgets/media_playback.dart';
import '../../../shared/widgets/playback_controls.dart';
import '../audio_repository.dart';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

String audioTime(Duration d) => playbackTime(d);

class AudioPlayer extends StatelessWidget {
  const AudioPlayer({
    super.key,
    required this.church,
    required this.file,
    required this.title,
    required this.source,
  });
  final String church, file, title;
  final Future<AudioSource> Function() source;
  @override
  Widget build(BuildContext context) => MediaPlayback(
    kind: 'audio',
    church: church,
    file: file,
    title: title,
    source: source,
    builder: (controller, retry) => ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (_, value, child) => value.hasError
          ? TextButton(onPressed: retry, child: const Text('재생을 다시 시도'))
          : PlaybackControls(controller: controller),
    ),
  );
}
