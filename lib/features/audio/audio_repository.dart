import '../../core/network/api_client.dart';

typedef AudioSource = ({Uri uri, Map<String, String> headers});
typedef NasPage = ({List<Map<String, dynamic>> items, int? next});

class AudioItem {
  const AudioItem(this.id, this.title, this.speaker, this.url, this.published);
  final int id;
  final String title, speaker, url;
  final bool published;

  Map<String, dynamic> get body => {
    'title': title,
    'speaker': speaker,
    'url': url,
    'published': published,
  };
}

class AudioRepository {
  AudioRepository(this.client);
  final ApiClient client;
  String _path(String church) => '/api/v1/churches/$church/audio';

  Future<List<AudioItem>> list(String church, bool manage) async {
    final rows = await client.get('${_path(church)}?manage=$manage') as List;
    return [
      for (final row in rows)
        AudioItem(
          row['id'],
          row['title'],
          row['speaker'],
          row['url'],
          row['published'],
        ),
    ];
  }

  Future<void> save(String church, AudioItem item) async {
    final path = _path(church);
    if (item.id == 0) {
      await client.post(path, body: item.body);
    } else {
      await client.patch('$path/${item.id}', body: item.body);
    }
  }

  Future<NasPage> browse(String church, String folder, int offset) async {
    final query = Uri(queryParameters: {'folder': folder, 'offset': '$offset'})
        .query;
    final data = await client.get('${_path(church)}/nas?$query');
    return (
      items: List<Map<String, dynamic>>.from(data['items']),
      next: data['next_offset'] as int?,
    );
  }

  Future<void> register(String church, String path, int offset) async {
    await client.post(
      '${_path(church)}/nas',
      body: {'path': path, 'offset': offset},
    );
  }

  Future<AudioSource> source(String church, AudioItem item, bool manage) async {
    if (item.url.isNotEmpty)
      return (uri: Uri.parse(item.url), headers: <String, String>{});
    final path = '${_path(church)}/${item.id}';
    final data = await client.post('$path/playback-session?manage=$manage');
    return (
      uri: client.baseUri.resolve('$path/stream'),
      headers: <String, String>{'X-Playback-Token': data['token'] as String},
    );
  }

  Future<void> remove(String church, int id) async {
    await client.delete('${_path(church)}/$id');
  }
}
