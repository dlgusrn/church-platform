part of 'video_screen.dart';

class YouTubePreview extends StatefulWidget {
  const YouTubePreview({super.key, required this.videoId});
  final String videoId;
  @override
  State<YouTubePreview> createState() => _YouTubePreviewState();
}

class _YouTubePreviewState extends State<YouTubePreview>
    with WidgetsBindingObserver {
  late YoutubePlayerController controller;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller = YoutubePlayerController.fromVideoId(
      videoId: widget.videoId,
      autoPlay: false,
      params: const YoutubePlayerParams(showFullscreenButton: true),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) controller.pauseVideo();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: YoutubePlayer(controller: controller),
  );
}

class SynologyVideoPlayer extends StatelessWidget {
  const SynologyVideoPlayer({super.key, required VideoItem this.video})
    : label = null,
      source = null,
      church = null,
      path = null;
  const SynologyVideoPlayer.folder(
    this.church,
    this.path,
    this.source, {
    this.label,
    super.key,
  }) : video = null;
  final VideoItem? video;
  final String? church, path, label;
  final PlaybackSource? source;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).videoRepository;
    final direct = video?.nasPath ?? path;
    final id = video?.churchId ?? church!;
    return MediaPlayback(
      kind: 'video',
      church: id,
      file: direct != null ? 'nas/$direct' : 'published/${video!.id}',
      title: video?.listTitle ?? label ?? path!.split('/').last,
      source:
          source ??
          () async {
            if (direct != null && repo is ApiVideoRepository) {
              return nasSource(repo.client, id, 'video', direct);
            }
            final session = await repo!.createPlaybackSession(
              video!.churchId,
              video!.id,
            );
            return (uri: session.url, headers: session.playbackHeaders);
          },
      builder: (controller, retry) => _VideoPlaybackSurface(
        controller: controller,
        onRetry: retry,
        onFullscreen: () async {
          if (Theme.of(context).platform == TargetPlatform.iOS &&
              await MediaPlayback.presentFullscreen(controller))
            return;
          if (!context.mounted || !controller.value.isInitialized) return;
          await Navigator.of(
            context,
            rootNavigator: true,
          ).push(_FullscreenVideoRoute(controller: controller));
        },
      ),
    );
  }
}

class _FullscreenVideoRoute extends PageRouteBuilder<void> {
  _FullscreenVideoRoute({required VideoPlayerController controller})
    : super(
        opaque: true,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => _FullscreenVideo(controller: controller),
      );
}

class _FullscreenVideo extends StatefulWidget {
  const _FullscreenVideo({required this.controller});
  final VideoPlayerController controller;

  @override
  State<_FullscreenVideo> createState() => _FullscreenVideoState();
}

class _FullscreenVideoState extends State<_FullscreenVideo> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: _VideoPlaybackSurface(
      controller: widget.controller,
      fullscreen: true,
      onFullscreen: () => Navigator.of(context).pop(),
    ),
  );
}

class _VideoPlaybackSurface extends StatelessWidget {
  const _VideoPlaybackSurface({
    required this.controller,
    required this.onFullscreen,
    this.onRetry,
    this.fullscreen = false,
  });
  final VideoPlayerController controller;
  final VoidCallback onFullscreen;
  final VoidCallback? onRetry;
  final bool fullscreen;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          if (value.hasError) {
            return Center(
              child: TextButton(
                onPressed: fullscreen ? onFullscreen : onRetry,
                child: Text(fullscreen ? '재생 오류 · 전체 화면 닫기' : '재생을 다시 시도'),
              ),
            );
          }
          final ratio = value.aspectRatio;
          final picture = AspectRatio(
            aspectRatio: ratio.isFinite && ratio > 0 ? ratio : 16 / 9,
            child: ColoredBox(
              color: Colors.black,
              child: VideoPlayer(controller),
            ),
          );
          if (!fullscreen) {
            return PlaybackControls(
              controller: controller,
              onFullscreen: onFullscreen,
              inlineVideo: picture,
            );
          }
          return Stack(
            fit: StackFit.expand,
            children: [
              Center(child: picture),
              if (Theme.of(context).platform == TargetPlatform.android &&
                  MediaPlayback.sessionFor(controller) != null)
                SafeArea(
                  child: AndroidView(
                    viewType: 'church_app/video_controls',
                    creationParams: {
                      'session': MediaPlayback.sessionFor(controller),
                    },
                    creationParamsCodec: const StandardMessageCodec(),
                  ),
                )
              else
                PlaybackControls(
                  controller: controller,
                  fullscreen: true,
                  onFullscreen: onFullscreen,
                ),
            ],
          );
        },
      );
}
