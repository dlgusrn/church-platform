import '../domain/notice_models.dart';
import 'notice_repository.dart';

class MockNoticeRepository implements ManagedNoticeRepository {
  int _nextId = 1;
  final Map<String, List<Notice>> _items = {};
  List<Notice> _forChurch(String churchId) =>
      _items.putIfAbsent(churchId, () => []);
  List<Notice> _visible(String churchId, {bool includeOwned = false}) {
    final result = _items.values.expand((items) => items).where((item) {
      final ids = item.audience?.churchIds;
      if (ids == null || (includeOwned && item.churchId == churchId))
        return item.churchId == churchId;
      return ids.isEmpty || ids.contains(churchId);
    }).toList();
    result.sort(
      (a, b) => a.isPinned == b.isPinned
          ? b.publishedAt.compareTo(a.publishedAt)
          : (a.isPinned ? -1 : 1),
    );
    return result;
  }

  @override
  Future<List<Notice>> managedPage(
    String churchId, {
    required int offset,
    required int limit,
  }) async =>
      _visible(churchId, includeOwned: true).skip(offset).take(limit).toList();

  @override
  Future<List<Notice>> listNotices(String churchId) async =>
      List.unmodifiable(_visible(churchId));
  @override
  Future<Notice> getNotice(String churchId, String noticeId) async => _visible(
    churchId,
    includeOwned: true,
  ).firstWhere((item) => item.id == noticeId);
  @override
  Future<Notice> createNotice(String churchId, NoticeDraft draft) async {
    final now = DateTime.now();
    final item = Notice(
      id: 'notice-${_nextId++}',
      churchId: churchId,
      audience: draft.audience,
      title: draft.title,
      content: draft.content,
      isPinned: draft.isPinned,
      publishedAt: now,
      createdAt: now,
      updatedAt: now,
    );
    _forChurch(churchId).insert(0, item);
    return item;
  }

  @override
  Future<Notice> updateNotice(
    String churchId,
    String noticeId,
    NoticeDraft draft,
  ) async {
    final items = _forChurch(churchId);
    final index = items.indexWhere((item) => item.id == noticeId);
    final old = items[index];
    final item = Notice(
      id: old.id,
      churchId: old.churchId,
      audience: draft.audience ?? old.audience,
      title: draft.title,
      content: draft.content,
      isPinned: draft.isPinned,
      publishedAt: old.publishedAt,
      createdAt: old.createdAt,
      updatedAt: DateTime.now(),
    );
    items[index] = item;
    return item;
  }

  @override
  Future<void> deleteNotice(String churchId, String noticeId) async =>
      _forChurch(churchId).removeWhere((item) => item.id == noticeId);
}
