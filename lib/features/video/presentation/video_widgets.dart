part of 'video_screen.dart';

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: selected ? AppColors.primary : AppColors.surfaceMuted,
    borderRadius: AppRadii.control,
    child: InkWell(
      borderRadius: AppRadii.control,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? AppColors.textOnPrimary : AppColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

class _Choice {
  const _Choice(this.year, this.month);
  final int year;
  final int? month;
}

class ArchiveSheet extends StatelessWidget {
  const ArchiveSheet({super.key, required this.items});
  final List<VideoArchive> items;
  @override
  Widget build(BuildContext context) {
    final years = items.map((x) => x.year).toSet().toList()
      ..sort((a, b) => b.compareTo(a));
    return ListView(
      children: [
        for (final year in years)
          ExpansionTile(
            title: Text('$year년'),
            children: [
              ListTile(
                title: const Text('전체'),
                onTap: () => Navigator.pop(context, _Choice(year, null)),
              ),
              for (final item
                  in (items.where((x) => x.year == year).toList()
                    ..sort((a, b) => b.month.compareTo(a.month))))
                ListTile(
                  title: Text('${item.month}월'),
                  trailing: Text('${item.videoCount}'),
                  onTap: () =>
                      Navigator.pop(context, _Choice(year, item.month)),
                ),
            ],
          ),
      ],
    );
  }
}

class CollectionStrip extends StatelessWidget {
  const CollectionStrip({super.key, required this.items, required this.onTap});
  final List<VideoCollection> items;
  final ValueChanged<VideoCollection> onTap;
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 92,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final item = items[i];
          return SizedBox(
            width: 180,
            child: Card(
              child: InkWell(
                borderRadius: AppRadii.card,
                onTap: () => onTap(item),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const Spacer(),
                      const Text(
                        '영상 모음',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class VideoCard extends StatelessWidget {
  const VideoCard({
    super.key,
    required this.video,
    this.category,
    this.collection,
    required this.onTap,
  });
  final VideoItem video;
  final String? category, collection;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(2),
            child: Thumbnail(video: video, width: 152, height: 85.5),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    dateLabel(video.recordedAt),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (category != null || collection != null)
                    Text(
                      [category, collection].whereType<String>().join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class Thumbnail extends StatelessWidget {
  const Thumbnail({
    super.key,
    required this.video,
    required this.width,
    required this.height,
  });
  final VideoItem video;
  final double width, height;
  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: width,
      height: height,
      color: AppColors.surfaceMuted,
      alignment: Alignment.center,
      child: Icon(
        video.sourceType == VideoSourceType.youtube
            ? Icons.play_circle_outline_rounded
            : Icons.video_library_outlined,
        color: AppColors.textMuted,
      ),
    );
    final url = video.thumbnailRef;
    return url == null || url.isEmpty
        ? fallback
        : Image.network(
            url,
            width: width,
            height: height,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => fallback,
          );
  }
}

String dateLabel(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}. ${d.month.toString().padLeft(2, '0')}. ${d.day.toString().padLeft(2, '0')}';

class _Empty extends StatelessWidget {
  const _Empty({required this.filtered});
  final bool filtered;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 70),
    child: Center(child: Text(filtered ? '조건에 맞는 영상이 없습니다.' : '등록된 영상이 없습니다.')),
  );
}
