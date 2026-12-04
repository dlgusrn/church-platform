String? liveVideoId(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !{'https', 'http'}.contains(uri.scheme)) return null;
  String? id;
  final segments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  if (uri.host == 'youtu.be' && segments.length == 1) {
    id = segments.first;
  } else if ({
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
  }.contains(uri.host)) {
    if (uri.path == '/watch') id = uri.queryParameters['v'];
    if (segments.length == 2 && segments.first == 'live') {
      id = segments.last;
    }
  }
  return id != null && RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) ? id : null;
}
