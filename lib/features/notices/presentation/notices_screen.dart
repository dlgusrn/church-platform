import 'notice_read.dart';
import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/permission/app_permission.dart';
import '../../../core/theme/app_tokens.dart';
import '../domain/notice_models.dart';
import '../data/notice_repository.dart';
import '../../../shared/widgets/paged_list.dart';
import 'notice_detail_screen.dart';
import 'notice_editor_screen.dart';

class NoticesScreen extends StatefulWidget {
  const NoticesScreen({super.key});
  @override
  State<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends State<NoticesScreen> {
  int revision = 0;
  bool includeOwned = false;

  void _reload() {
    if (mounted) setState(() => revision++);
  }

  Future<void> _openCreate() async {
    final created = await Navigator.of(context).push<Notice>(
      MaterialPageRoute(builder: (_) => const NoticeEditorScreen()),
    );
    if (created != null) _reload();
  }

  Future<void> _openDetail(Notice notice) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            NoticeDetailScreen(noticeId: notice.id, onUpdated: _reload),
      ),
    );
    if (changed == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final repository = state.noticeRepository;
    final canManage = state.currentUser?.isPlatformAdmin == true;
    return Scaffold(
      appBar: AppBar(
        title: Text(includeOwned && canManage ? '공지 관리' : '공지사항'),
        actions: [
          if (canManage)
            IconButton(
              tooltip: includeOwned ? '노출 중인 공지만 보기' : '다른 교회에만 게시한 공지도 관리',
              icon: Icon(
                includeOwned ? Icons.folder_open : Icons.folder_outlined,
              ),
              onPressed: () => setState(() => includeOwned = !includeOwned),
            ),
          if (state.has(AppPermission.noticeCreate))
            IconButton(
              tooltip: '공지 작성',
              onPressed: _openCreate,
              icon: const Icon(Icons.add_rounded),
            ),
        ],
      ),
      body: PagedList<Notice>(
        refreshInterval: const Duration(seconds: 30),
        itemId: (item) => item.id,
        key: ValueKey((
          state.activeMembership?.id,
          revision,
          includeOwned && canManage,
        )),
        fetch: (offset, limit) => state.has(AppPermission.noticeView)
            ? includeOwned && canManage && repository is ManagedNoticeRepository
                  ? repository.managedPage(
                      state.activeMembership!.church.id,
                      offset: offset,
                      limit: limit,
                    )
                  : repository.page(
                      state.activeMembership!.church.id,
                      offset: offset,
                      limit: limit,
                    )
            : Future.value(const <Notice>[]),
        empty: const _NoticeListEmpty(),
        errorMessage: '공지사항을 불러오지 못했습니다. 잠시 후 다시 시도해주세요.',
        item: (notice) => Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: _NoticeListItem(
            notice: notice,
            onTap: () => _openDetail(notice),
          ),
        ),
      ),
    );
  }
}

class _NoticeListItem extends StatelessWidget {
  const _NoticeListItem({required this.notice, required this.onTap});

  final Notice notice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Semantics(
      button: true,
      label: notice.isPinned ? '고정 공지 ${notice.title}' : notice.title,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        title: NoticeTitle(
          notice,
          lines: 2,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Row(
            children: [
              if (notice.isPinned) ...[
                const Icon(
                  Icons.push_pin_outlined,
                  size: 15,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  '고정',
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: AppColors.primary),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Flexible(child: Text(notice.listDate)),
              if (notice.audience != null &&
                  !notice.audience!.isLocal(notice.churchId))
                Text(' · ${notice.audience!.label(notice.churchId)}'),
            ],
          ),
        ),
        trailing: const ExcludeSemantics(
          child: Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
        ),
      ),
    ),
  );
}

class _NoticeListEmpty extends StatelessWidget {
  const _NoticeListEmpty();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.campaign_outlined,
            size: 36,
            color: AppColors.textMuted,
          ),
          const SizedBox(height: AppSpacing.md),
          Text('공지사항이 없습니다.', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '새로운 소식이 등록되면 이곳에서 확인할 수 있습니다.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    ),
  );
}
