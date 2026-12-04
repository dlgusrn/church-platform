import '../lib/features/live/domain/live_video_id.dart';
import '../lib/shared/widgets/page_merge.dart';

void main() {
  const urls = <String, String?>{
    'https://youtu.be/a-1_X?t=3': 'a-1_X',
    'https://youtube.com/watch?v=abc&t=10': 'abc',
    'https://www.youtube.com/live/abc?si=1': 'abc',
    ' https://m.youtube.com/watch?v=A ': 'A',
    'https://youtu.be/': null,
    'https://youtube.com/watch': null,
    'https://youtube.com/watch?v=': null,
    'https://youtube.com/live/': null,
    'https://youtube.com/watch?other=v=abc': null,
    'https://youtube.com/channel/abc': null,
    'bad': null,
  };
  for (final entry in urls.entries) {
    if (liveVideoId(entry.key) != entry.value) throw StateError(entry.key);
  }

  // Fresh row objects on every request, as with decoded API responses.
  for (final legacy in [false, true]) {
    for (var count = 0; count <= 100; count++) {
      final items = <Map<String, int>>[];
      var requests = 0;
      bool more;
      do {
        if (++requests > 6) throw StateError('Repeated page: $legacy/$count');
        final rows = List.generate(count, (i) => {'id': i});
        final page = legacy ? rows : rows.skip(items.length).take(21).toList();
        more = appendPage(items, page, 20, (row) => row['id']!);
      } while (more);
      final expected = legacy
          ? (count == 21 ? 2 : 1)
          : (count == 0 ? 1 : (count + 19) ~/ 20);
      if (requests != expected ||
          items.length != count ||
          items.asMap().entries.any((e) => e.key != e.value['id'])) {
        throw StateError('Incorrect page: $legacy/$count');
      }
    }
  }
  print('Passed 11 LIVE URL cases and 202 paging cases.');
}
