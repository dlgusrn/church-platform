import 'package:flutter/material.dart';

import '../../video/presentation/video_screen.dart';
import '../../home/domain/home_models.dart';
import '../data/live_access_service.dart';

class LivePlayerScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final videoId = liveVideoId(live.youtubeUrl);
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
            if (videoId != null)
              YouTubePreview(videoId: videoId)
            else
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('방송 주소를 확인해주세요.', style: TextStyle(color: Colors.white)),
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

String? liveVideoId(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !{'https', 'http'}.contains(uri.scheme)) return null;
  String? id;
  final segments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  if (uri.host == 'youtu.be' && segments.length == 1) {
    id = segments.first;
  } else if ({'youtube.com', 'www.youtube.com', 'm.youtube.com'}.contains(uri.host)) {
    if (uri.path == '/watch') id = uri.queryParameters['v'];
    if (segments.length == 2 && segments.first == 'live') {
      id = segments.last;
    }
  }
  return id != null && RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) ? id : null;
}
