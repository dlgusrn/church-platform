part of 'video_screen.dart';

Widget _tile(BuildContext context, VideoItem video, String? category, String? collection) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: VideoCard(
        video: video,
        category: category,
        collection: collection,
        onTap: () => Navigator.push(context, MaterialPageRoute(
          builder: (_) => VideoDetail(video: video, category: category, collection: collection),
        )),
      ),
    );

class CollectionDetail extends StatelessWidget {
  const CollectionDetail({super.key, required this.collection, required this.repo, this.category});
  final VideoCollection collection;
  final VideoRepository repo;
  final String? category;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('영상 모음')),
    body: PagedList<VideoItem>(
      itemId: (item) => item.id,
      fetch: (offset, limit) => repo.page(collection.churchId,
          filters: VideoFilters(collectionId: collection.id), offset: offset, limit: limit),
      header: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(collection.title, style: Theme.of(context).textTheme.titleLarge),
        if (collection.description?.isNotEmpty == true) Text(collection.description!),
        const SizedBox(height: 20),
      ]),
      empty: const _Empty(filtered: false),
      item: (video) => _tile(context, video, category, collection.title),
    ),
  );
}

class VideoDetail extends StatelessWidget {
  const VideoDetail({
    super.key,
    required this.video,
    this.category,
    this.collection,
  });
  final VideoItem video;
  final String? category, collection;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('영상')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: AppRadii.card,
            child: switch (video.sourceType) {
              VideoSourceType.youtube => YouTubePreview(
                videoId: video.sourceRef,
              ),
              VideoSourceType.synology => SynologyVideoPlayer(video: video),
              _ => Thumbnail(
                video: video,
                width: double.infinity,
                height: double.infinity,
              ),
            },
          ),
        ),
        const SizedBox(height: 24),
        Text(video.title, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        Text(dateLabel(video.recordedAt)),
        if (category != null || collection != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final label in [category, collection].whereType<String>())
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: const BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: AppRadii.control,
                    ),
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: AppColors.primaryStrong),
                    ),
                  ),
              ],
            ),
          ),
        if (video.description?.isNotEmpty == true) ...[
          const SizedBox(height: 24),
          Text('설명', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            video.description!,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ],
      ],
    ),
  );
}
