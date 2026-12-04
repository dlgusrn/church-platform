import '../../../shared/models/notice_audience.dart';

class PopupNoticeImage {
  const PopupNoticeImage({
    required this.contentType,
    required this.size,
    required this.url,
  });
  final String contentType;
  final int size;
  final String url;
}

class PopupNotice {
  final NoticeAudience? audience;
  const PopupNotice({
    this.audience,
    required this.id,
    required this.churchId,
    required this.authorMembershipId,
    required this.title,
    required this.content,
    required this.startsAt,
    required this.endsAt,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
    this.image,
  });
  final String id, churchId, authorMembershipId, title, content;
  final DateTime startsAt, endsAt, createdAt, updatedAt;
  final bool isActive;
  final PopupNoticeImage? image;
}

class PopupNoticeDraft {
  final NoticeAudience? audience;
  const PopupNoticeDraft({
    this.audience,
    required this.title,
    required this.content,
    required this.startsAt,
    required this.endsAt,
    this.isActive = false,
  });
  final String title, content;
  final DateTime startsAt, endsAt;
  final bool isActive;
}
