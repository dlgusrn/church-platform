import '../../../shared/models/notice_audience.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_model_mapper.dart';
import '../domain/notice_models.dart';
import 'notice_repository.dart';

class ApiNoticeRepository
    implements PagedNoticeRepository, ManagedNoticeRepository {
  @override
  Future<List<Notice>> managedPage(
    String churchId, {
    required int offset,
    required int limit,
  }) => fetchPage(churchId, offset: offset, limit: limit, includeOwned: true);

  ApiNoticeRepository(this.client);
  final ApiClient client;

  @override
  Future<List<Notice>> fetchPage(
    String churchId, {
    required int offset,
    required int limit,
    bool includeOwned = false,
  }) async {
    final path =
        '/api/v1/churches/$churchId/notices?offset=$offset&limit=$limit${includeOwned ? '&include_owned=true' : ''}';
    return (await client.get(path) as List).map(_notice).toList();
  }

  @override
  Future<List<Notice>> listNotices(String churchId) async {
    try {
      return (await client.get('/api/v1/churches/$churchId/notices') as List)
          .map(_notice)
          .toList(growable: false);
    } on ApiException catch (error) {
      throw NoticeDataException(error.message, statusCode: error.statusCode);
    }
  }

  @override
  Future<Notice> getNotice(String churchId, String noticeId) =>
      _one(() => client.get('/api/v1/churches/$churchId/notices/$noticeId'));
  @override
  Future<Notice> createNotice(String churchId, NoticeDraft draft) => _one(
    () => client.post('/api/v1/churches/$churchId/notices', body: _body(draft)),
  );
  @override
  Future<Notice> updateNotice(
    String churchId,
    String noticeId,
    NoticeDraft draft,
  ) => _one(
    () => client.patch(
      '/api/v1/churches/$churchId/notices/$noticeId',
      body: _body(draft),
    ),
  );
  @override
  Future<void> deleteNotice(String churchId, String noticeId) async {
    try {
      await client.delete('/api/v1/churches/$churchId/notices/$noticeId');
    } on ApiException catch (error) {
      throw NoticeDataException(error.message, statusCode: error.statusCode);
    }
  }

  Future<Notice> _one(Future<dynamic> Function() request) async {
    try {
      return _notice(await request());
    } on ApiException catch (error) {
      throw NoticeDataException(error.message, statusCode: error.statusCode);
    }
  }

  static Map<String, dynamic> _body(NoticeDraft draft) => {
    if (draft.audience != null) 'audience': draft.audience!.toJson(),
    'title': draft.title,
    'content': draft.content,
    'is_pinned': draft.isPinned,
  };
  static Notice _notice(dynamic json) {
    final map = ApiModelMapper.asMap(json);
    return Notice(
      fromWeb: map['from_web'] == true,
      hasImage: map['has_image'] == true,
      audience: NoticeAudience.parse(map['audience']),
      id: '${map['id']}',
      churchId: '${map['church_id']}',
      title: map['title'] as String,
      content: map['content'] as String,
      isPinned: map['is_pinned'] as bool,
      publishedAt: DateTime.parse(map['published_at'] as String),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}
