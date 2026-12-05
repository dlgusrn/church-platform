import '../../core/network/api_client.dart';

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

  Future<void> remove(String church, int id) async {
    await client.delete('${_path(church)}/$id');
  }
}
