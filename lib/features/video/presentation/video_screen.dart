import '../../../shared/widgets/media_playback.dart';
import '../../../shared/widgets/playback_controls.dart';
import '../../../shared/widgets/nas_folders.dart';
import '../data/api_video_repository.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../../../app/app_scope.dart';
import '../../../core/permission/app_permission.dart';
import '../../../shared/widgets/paged_list.dart';
import '../../../core/theme/app_tokens.dart';
import '../data/video_repository.dart';
import '../domain/video_models.dart';

part 'video_widgets.dart';
part 'video_detail.dart';
part 'video_players.dart';

class VideoScreen extends StatelessWidget {
  const VideoScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final repo = state.videoRepository;
    final id = state.activeMembership?.church.id;
    if (id == null || !state.has(AppPermission.mediaVideoView))
      return const SizedBox.shrink();
    if (repo is! ApiVideoRepository) {
      return Scaffold(
        appBar: AppBar(title: const Text('영상')),
        body: const _PublishedVideos(),
      );
    }
    return NasFolders(
      key: ValueKey((id, state.currentUser?.id)),
      client: repo.client,
      church: id,
      kind: 'video',
      player: (path, title, source) => SingleChildScrollView(
        child: SynologyVideoPlayer.folder(id, path, source, label: title),
      ),
    );
  }
}

class _PublishedVideos extends StatefulWidget {
  const _PublishedVideos();
  @override
  State<_PublishedVideos> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<_PublishedVideos> {
  VideoFilters filters = const VideoFilters();
  int revision = 0;
  List<VideoArchive> archive = const [];
  List<VideoCategory> categories = const [];
  List<VideoCollection> collections = const [];
  Object? error;
  int generation = 0;
  String? churchId;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final id = AppScope.of(context).activeMembership?.church.id;
    if (id != churchId) {
      churchId = id;
      filters = const VideoFilters();
      archive = [];
      categories = [];
      collections = [];
      load();
    }
  }

  Future<void> load() async {
    final state = AppScope.of(context);
    final id = state.activeMembership?.church.id;
    final repo = state.videoRepository;
    final g = ++generation;
    if (id == null || repo == null) return;
    setState(() => error = null);
    try {
      final r = await Future.wait<Object>([
        repo.getArchive(id),
        repo.listCategories(id),
        repo.listCollections(id),
      ]);
      if (!mounted ||
          g != generation ||
          AppScope.of(context).activeMembership?.church.id != id)
        return;
      setState(() {
        archive = r[0] as List<VideoArchive>;
        categories = (r[1] as List<VideoCategory>)
            .where((x) => x.isActive)
            .toList();
        collections = r[2] as List<VideoCollection>;
      });
    } catch (e) {
      if (mounted && g == generation) setState(() => error = e);
    }
  }

  void setFilter(VideoFilters value) {
    if (!mounted) return;
    setState(() {
      filters = value;
      revision++;
    });
  }

  String? category(String? id) => id == null
      ? null
      : categories.where((x) => x.id == id).map((x) => x.name).firstOrNull;
  String? collection(String? id) => id == null
      ? null
      : collections.where((x) => x.id == id).map((x) => x.title).firstOrNull;
  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).videoRepository;
    final id = churchId;
    final selected = filters;
    return Scaffold(
      body: repo == null || id == null
          ? const _Empty(filtered: false)
          : PagedList<VideoItem>(
              itemId: (item) => item.id,
              key: ValueKey((id, revision)),
              fetch: (offset, limit) => repo.page(
                id,
                filters: selected,
                offset: offset,
                limit: limit,
              ),
              refreshHeader: load,
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (error != null)
                    TextButton(
                      onPressed: load,
                      child: const Text('분류 다시 불러오기'),
                    ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _FilterChip(
                          label: '최신',
                          selected:
                              filters.year == null &&
                              filters.categoryId == null &&
                              filters.collectionId == null,
                          onTap: () => setFilter(const VideoFilters()),
                        ),
                        const SizedBox(width: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            ActionChip(
                              label: Text(
                                filters.year == null
                                    ? '기간'
                                    : '${filters.year}년${filters.month == null ? '' : ' ${filters.month}월'}',
                              ),
                              onPressed: archive.isEmpty ? null : pickArchive,
                            ),
                            ActionChip(
                              label: Text(
                                category(filters.categoryId) ?? '카테고리',
                              ),
                              onPressed: categories.isEmpty
                                  ? null
                                  : pickCategory,
                            ),
                            if (filters.year != null ||
                                filters.collectionId != null ||
                                filters.categoryId != null)
                              TextButton(
                                onPressed: () =>
                                    setFilter(const VideoFilters()),
                                child: const Text('전체'),
                              ),
                          ],
                        ),
                        if (collections.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          _FilterChip(
                            label: collection(filters.collectionId) ?? '컬렉션',
                            selected: filters.collectionId != null,
                            onTap: pickCollection,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (collections.isNotEmpty && filters.collectionId == null)
                    CollectionStrip(
                      items: collections,
                      onTap: (c) => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => CollectionDetail(
                            collection: c,
                            repo: AppScope.of(context).videoRepository!,
                            category: category(c.categoryId),
                          ),
                        ),
                      ),
                    ),
                  if (collections.isNotEmpty) const SizedBox(height: 24),
                  Text(
                    filters.year == null ? '최신 영상' : '${filters.year}년 영상',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                ],
              ),
              empty: _Empty(
                filtered:
                    filters.year != null ||
                    filters.categoryId != null ||
                    filters.collectionId != null,
              ),
              item: (video) => _tile(
                context,
                video,
                category(video.categoryId),
                collection(video.collectionId),
              ),
            ),
    );
  }

  Future<void> pickArchive() async {
    final selected = await showModalBottomSheet<_Choice>(
      context: context,
      showDragHandle: true,
      builder: (_) => ArchiveSheet(items: archive),
    );
    if (selected != null)
      setFilter(
        VideoFilters(
          year: selected.year,
          month: selected.month,
          collectionId: filters.collectionId,
          categoryId: filters.categoryId,
        ),
      );
  }

  Future<void> pickCategory() async {
    final picked = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      builder: (_) => ListView(
        children: [
          ListTile(
            title: const Text('전체 카테고리'),
            onTap: () => Navigator.pop(context, ''),
          ),
          ...categories.map(
            (c) => ListTile(
              title: Text(c.name),
              onTap: () => Navigator.pop(context, c.id),
            ),
          ),
        ],
      ),
    );
    if (picked != null)
      setFilter(
        VideoFilters(
          year: filters.year,
          month: filters.month,
          categoryId: picked.isEmpty ? null : picked,
          collectionId: filters.collectionId,
        ),
      );
  }

  Future<void> pickCollection() async {
    final picked = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      builder: (_) => ListView(
        children: [
          ListTile(
            title: const Text('전체 컬렉션'),
            onTap: () => Navigator.pop(context, ''),
          ),
          ...collections.map(
            (c) => ListTile(
              title: Text(c.title),
              onTap: () => Navigator.pop(context, c.id),
            ),
          ),
        ],
      ),
    );
    if (picked != null)
      setFilter(
        VideoFilters(
          year: filters.year,
          month: filters.month,
          categoryId: filters.categoryId,
          collectionId: picked.isEmpty ? null : picked,
        ),
      );
  }
}
