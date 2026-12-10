import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';

// NAS paths preserve the original date prefix even when a legacy title omits it.
String nasFileName(String path) => path.split('/').last;

String nasFileStem(String path) {
  final name = nasFileName(path);
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

typedef MediaSource = ({Uri uri, Map<String, String> headers});

typedef NasPlayer = Widget Function(
  String path,
  String title,
  Future<MediaSource> Function() source,
);

Future<MediaSource> nasSource(
  ApiClient client,
  String church,
  String kind,
  String path,
) async {
  final base = '/api/v1/churches/$church/nas/$kind';
  final result = await client.post(
    '$base/playback-session',
    body: {'path': path},
  );
  return (
    uri: client.baseUri.resolve(
      '$base/stream?request=${DateTime.now().microsecondsSinceEpoch}',
    ),
    headers: <String, String>{'X-Playback-Token': result['token'] as String},
  );
}

class NasFolders extends StatefulWidget {
  const NasFolders({
    super.key,
    required this.client,
    required this.church,
    required this.kind,
    required this.player,
    this.folder = '',
    this.label,
    this.query,
  });
  final String? label, query;
  final ApiClient client;
  final String church, kind, folder;
  final NasPlayer player;
  @override
  State<NasFolders> createState() => _FoldersState();
}

class _FoldersState extends State<NasFolders> {
  String get base => '/api/v1/churches/${widget.church}/nas/${widget.kind}';
  final items = <Map<String, dynamic>>[];
  int? next = 0;
  bool loading = false;
  String? error;
  bool get video => widget.kind == 'video';
  Map<String, int> counts = {};
  Timer? retryCounts, retrySearch, refresh;
  int generation = 0;

  @override
  void dispose() {
    refresh?.cancel();
    retrySearch?.cancel();
    retryCounts?.cancel();
    super.dispose();
  }

  Future<void> loadCounts(int request) async {
    try {
      final query = Uri(queryParameters: {'folder': widget.folder}).query;
      final result = await widget.client.get('$base/folder-counts?$query');
      if (!mounted || request != generation) return;
      if (result['pending'] == true) {
        retryCounts = Timer(
          const Duration(seconds: 5),
          () => loadCounts(request),
        );
      } else {
        setState(() => counts = Map<String, int>.from(result['counts'] ?? {}));
      }
    } catch (_) {
      // Counts are optional. Keep the folder usable if the scan fails.
    }
  }

  int compareFiles(Map<String, dynamic> a, Map<String, dynamic> b) {
    if (a['folder'] != b['folder']) return a['folder'] == true ? -1 : 1;
    return (a['path'] as String).compareTo(b['path'] as String);
  }

  @override
  void initState() {
    super.initState();
    load();
    if (widget.query == null) {
      refresh = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed &&
            ModalRoute.of(context)?.isCurrent == true &&
            !loading &&
            error == null) {
          unawaited(load(reset: true, quiet: true));
        }
      });
    }
  }

  Future<void> load({bool reset = false, bool quiet = false}) async {
    if (loading) return;
    retrySearch?.cancel();
    retryCounts?.cancel();
    final request = ++generation;
    setState(() {
      if (reset) {
        if (!quiet) {
          items.clear();
          counts = {};
        }
        next = 0;
      }
      loading = true;
      error = null;
    });
    try {
      do {
        final offset = next ?? 0;
        final query = Uri(
          queryParameters: {
            if (widget.query == null)
              'folder': widget.folder
            else
              'q': widget.query!,
            'offset': '$offset',
          },
        ).query;
        final route = widget.query == null ? 'folders' : 'search';
        final result = await widget.client.get('$base/$route?$query');
        if (!mounted) return;
        if (result['pending'] == true) {
          retrySearch = Timer(
            const Duration(seconds: 3),
            () => load(reset: true),
          );
          return;
        }
        final following = result['next_offset'] as int?;
        setState(() {
          if (reset && offset == 0) items.clear();
          items.addAll(List<Map<String, dynamic>>.from(result['items']));
          if (widget.query == null) items.sort(compareFiles);
          next = following != null && following > offset ? following : null;
        });
      } while (next != null && widget.query == null);
      if (items.any((item) => item['folder'] == true)) {
        unawaited(loadCounts(request));
      }
    } catch (e) {
      if (quiet) {
        items.clear();
        next = 0;
      }
      error = e is ApiException && e.statusCode == 404
          ? '이 교회에 연결된 NAS 폴더가 없습니다.'
          : e is ApiException && e.statusCode == 403
          ? '열람 권한이 없습니다.'
          : '폴더를 불러오지 못했습니다.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void open(Map<String, dynamic> item) {
    final path = item['path'] as String;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => item['folder'] == true
            ? NasFolders(
                client: widget.client,
                church: widget.church,
                kind: widget.kind,
                player: widget.player,
                folder: path,
                label: item['name'],
              )
            : Scaffold(
                appBar: AppBar(title: Text(nasFileName(path))),
                body: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: widget.player(
                      path,
                      nasFileName(path),
                      () => nasSource(
                        widget.client,
                        widget.church,
                        widget.kind,
                        path,
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Future<void> search() async {
    var term = widget.query ?? "";
    final q = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('전체 파일 검색'),
        content: TextFormField(
          autofocus: true,
          initialValue: term,
          onChanged: (v) => term = v,
          maxLength: 150,
          decoration: const InputDecoration(hintText: '파일명, 경로, 제목 또는 날짜'),
          textInputAction: TextInputAction.search,
          onFieldSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx, term.trim());
            },
            child: const Text('검색'),
          ),
        ],
      ),
    );
    if (!mounted || q == null || q.isEmpty) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => NasFolders(
          client: widget.client,
          church: widget.church,
          kind: widget.kind,
          player: widget.player,
          query: q,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.query ??
            widget.label ??
            (widget.folder.isEmpty
                ? (video ? '영상' : '음성')
                : widget.folder.split('/').last),
      ),
      actions: [
        IconButton(
          tooltip: '전체 검색',
          icon: const Icon(Icons.search),
          onPressed: search,
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: () => load(reset: true),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: items.length + 1,
        itemBuilder: (context, i) {
          if (i == items.length) {
            if (loading) return const LinearProgressIndicator();
            if (retrySearch?.isActive == true)
              return const Center(child: Text('검색 목록을 준비하고 있습니다…'));
            if (error != null) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Text(error!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('다시 확인'),
                    ),
                  ],
                ),
              );
            }
            if (next != null)
              return TextButton(onPressed: load, child: const Text('더 보기'));
            return items.isEmpty
                ? const Center(child: Text('표시할 파일이 없습니다.'))
                : const SizedBox.shrink();
          }
          final item = items[i], folder = item['folder'] == true;
          final path = item['path'] as String;
          final count = folder ? counts[nasFileName(path)] : null;
          final tile = ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 6,
            ),
            leading: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                folder
                    ? Icons.folder_outlined
                    : video
                    ? Icons.movie_outlined
                    : Icons.music_note,
                color: Theme.of(context).colorScheme.primary,
                size: 28,
              ),
            ),
            title: Text(folder ? item['name'] : nasFileName(path)),
            subtitle: folder
                ? (count == null
                      ? null
                      : Text('${video ? '영상' : '음성'} $count개'))
                : Text(
                    nasFileStem(path),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
            trailing: Icon(
              folder ? Icons.chevron_right : Icons.play_circle_outline,
            ),
            onTap: () => open(item),
          );
          return Column(children: [tile, const Divider(height: 1, indent: 88)]);
        },
      ),
    ),
  );
}

class SermonCard extends StatelessWidget {
  const SermonCard({
    super.key,
    required this.title,
    required this.preview,
    required this.details,
    required this.onTap,
    this.trailing,
  });
  final String title;
  final Widget preview;
  final List<String> details;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Row(
        children: [
          Flexible(
            flex: 2,
            child: AspectRatio(aspectRatio: 16 / 9, child: preview),
          ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final line in details.where((s) => s.isNotEmpty))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    ),
  );
}
