import 'dart:typed_data';

import '../data/api_notice_repository.dart';
import 'notice_read.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/permission/app_permission.dart';
import '../../../core/theme/app_tokens.dart';
import '../data/notice_repository.dart';
import '../domain/notice_models.dart';
import 'notice_editor_screen.dart';

class NoticeDetailScreen extends StatefulWidget {
  const NoticeDetailScreen({super.key, required this.noticeId, this.onUpdated});
  final VoidCallback? onUpdated;
  final String noticeId;
  @override
  State<NoticeDetailScreen> createState() => _NoticeDetailScreenState();
}

class _NoticeDetailScreenState extends State<NoticeDetailScreen> {
  late Future<Notice> _notice;
  bool _marked = false;
  bool _loaded = false;
  bool _refreshing = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing ||
        _deleting ||
        ModalRoute.isCurrentOf(context) != true ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused)
      return;
    final state = AppScope.of(context);
    final membership = state.activeMembership?.id;
    if (membership == null || !state.has(AppPermission.noticeView)) return;
    final previous = _notice;
    bool current() =>
        mounted &&
        previous == _notice &&
        !_deleting &&
        state.activeMembership?.id == membership &&
        ModalRoute.isCurrentOf(context) == true;
    _refreshing = true;
    try {
      final latest = await state.loadNotice(widget.noticeId);
      if (current()) {
        setState(() {
          _notice = Future.value(latest);
        });
      }
    } on NoticeDataException catch (error) {
      if (current() && (error.statusCode == 403 || error.statusCode == 404)) {
        _timer?.cancel();
        state.refreshRecentNotices();
        final messenger = ScaffoldMessenger.of(context);
        widget.onUpdated?.call();
        Navigator.pop(context);
        messenger.showSnackBar(
          const SnackBar(content: Text('더 이상 볼 수 없는 공지입니다.')),
        );
      }
    } catch (_) {
      // Keep the last readable copy until the next successful request.
    } finally {
      _refreshing = false;
    }
  }

  bool _deleting = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
    _notice = AppScope.of(context).loadNotice(widget.noticeId);
  }

  Future<void> _edit(Notice notice) async {
    final updatedNotice = await Navigator.of(context).push<Notice>(
      MaterialPageRoute(builder: (_) => NoticeEditorScreen(notice: notice)),
    );
    if (updatedNotice == null || !mounted) return;
    setState(() {
      _notice = Future.value(updatedNotice);
    });
    widget.onUpdated?.call();
  }

  Future<void> _delete() async {
    if (_deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('공지사항을 삭제하시겠습니까?'),
        content: const Text('삭제한 공지사항은 복구할 수 없습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      await AppScope.of(context).deleteNotice(widget.noticeId);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('공지사항을 삭제하지 못했습니다.')));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return FutureBuilder<Notice>(
      future: _notice,
      builder: (context, snapshot) {
        final notice = snapshot.data;
        final user = state.currentUser?.id;
        if (!_marked && user != null && notice != null && !snapshot.hasError) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                _marked ||
                ModalRoute.of(context)?.isCurrent != true ||
                state.currentUser?.id != user)
              return;
            _marked = true;
            NoticeReads.mark(user, notice);
          });
        }
        final canEdit =
            notice != null &&
            !notice.fromWeb &&
            notice.churchId == state.activeMembership?.church.id &&
            (notice.audience == null ||
                notice.audience!.isLocal(notice.churchId) ||
                state.currentUser?.isPlatformAdmin == true);
        return Scaffold(
          appBar: AppBar(
            title: const Text('공지사항'),
            actions: [
              if (canEdit && state.has(AppPermission.noticeUpdate))
                IconButton(
                  tooltip: '공지 수정',
                  onPressed: () => _edit(notice),
                  icon: const Icon(Icons.edit_outlined),
                ),
              if (canEdit && state.has(AppPermission.noticeDelete))
                IconButton(
                  tooltip: '공지 삭제',
                  onPressed: _deleting ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                ),
            ],
          ),
          body: snapshot.hasError
              ? const Center(child: Text('공지사항을 찾을 수 없습니다.'))
              : notice == null
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.pageHorizontal,
                    AppSpacing.pageVertical,
                    AppSpacing.pageHorizontal,
                    32,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (notice.isPinned) const _PinnedLabel(),
                      Text(
                        notice.title,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        notice.detailDate,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                        child: Divider(),
                      ),
                      if (notice.hasImage)
                        _Attachment(
                          key: ValueKey(
                            '${state.activeMembership?.id}/${notice.id}/${notice.updatedAt}',
                          ),
                          id: notice.id,
                        ),
                      SelectableText(
                        notice.content,
                        style: Theme.of(context).textTheme.bodyLarge
                            ?.copyWith(height: 1.7),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

class _Attachment extends StatefulWidget {
  const _Attachment({super.key, required this.id});
  final String id;
  @override
  State<_Attachment> createState() => _AttachmentState();
}

class _AttachmentState extends State<_Attachment> {
  Future<Uint8List>? data;
  Future<Uint8List> load() async {
    final state = AppScope.of(context);
    final repo = state.noticeRepository as ApiNoticeRepository;
    final church = state.activeMembership!.church.id;
    return Uint8List.fromList(
      await repo.client.getBytes(
        '/api/v1/churches/$church/notices/${widget.id}/image',
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: data ??= load(),
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return OutlinedButton(
          onPressed: () => setState(() => data = null),
          child: const Text('첨부 이미지 다시 보기'),
        );
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final image = Image.memory(snapshot.data!, semanticLabel: '공지 첨부 이미지');
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: InkWell(
          onTap: () => showDialog<void>(
            context: context,
            builder: (ctx) => Dialog.fullscreen(
              child: Scaffold(
                appBar: AppBar(leading: const CloseButton()),
                body: InteractiveViewer(
                  maxScale: 6,
                  child: Center(child: image),
                ),
              ),
            ),
          ),
          child: image,
        ),
      );
    },
  );
}

class _PinnedLabel extends StatelessWidget {
  const _PinnedLabel();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: Semantics(
      label: '고정 공지',
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: const BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.all(AppRadii.small),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.push_pin_outlined, size: 16, color: AppColors.primary),
            SizedBox(width: AppSpacing.xs),
            Text(
              '고정',
              style: TextStyle(
                color: AppColors.primary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
