import '../domain/notice_models.dart';

abstract interface class NoticeRepository {
  Future<List<Notice>> listNotices(String churchId);
  Future<Notice> getNotice(String churchId, String noticeId);
  Future<Notice> createNotice(String churchId, NoticeDraft draft);
  Future<Notice> updateNotice(
    String churchId,
    String noticeId,
    NoticeDraft draft,
  );
  Future<void> deleteNotice(String churchId, String noticeId);
}

class NoticeDataException implements Exception {
  const NoticeDataException(this.message, {this.statusCode});
  final int? statusCode;
  final String message;
  @override
  String toString() => message;
}

abstract interface class PagedNoticeRepository implements NoticeRepository {
  Future<List<Notice>> fetchPage(
    String churchId, {
    required int offset,
    required int limit,
  });
}

extension NoticePages on NoticeRepository {
  Future<List<Notice>> page(
    String churchId, {
    required int offset,
    required int limit,
  }) async {
    final repository = this;
    if (repository is PagedNoticeRepository) {
      return repository.fetchPage(churchId, offset: offset, limit: limit);
    }
    return (await listNotices(churchId)).skip(offset).take(limit).toList();
  }
}

abstract interface class ManagedNoticeRepository implements NoticeRepository {
  Future<List<Notice>> managedPage(
    String churchId, {
    required int offset,
    required int limit,
  });
}
