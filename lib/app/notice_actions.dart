part of 'app_state.dart';

mixin _NoticeActions {
  ChurchMembership? get activeMembership;
  NoticeRepository get noticeRepository;
  PopupNoticeRepository? get popupNoticeRepository;
  bool has(AppPermission permission);
  Future<void> _reloadHomeNotices(String churchId);

  Future<List<Notice>> loadNotices() async {
    final churchId = activeMembership?.church.id;
    if (churchId == null || !has(AppPermission.noticeView)) return const [];
    return noticeRepository.listNotices(churchId);
  }

  Future<Notice> loadNotice(String noticeId) =>
      noticeRepository.getNotice(activeMembership!.church.id, noticeId);

  Future<Notice> saveNotice(NoticeDraft draft, {String? noticeId}) {
    final churchId = activeMembership!.church.id;
    final request = noticeId == null
        ? noticeRepository.createNotice(churchId, draft)
        : noticeRepository.updateNotice(churchId, noticeId, draft);
    return request.then((notice) async {
      await _reloadHomeNotices(churchId);
      return notice;
    });
  }

  Future<void> deleteNotice(String noticeId) async {
    final churchId = activeMembership!.church.id;
    await noticeRepository.deleteNotice(churchId, noticeId);
    await _reloadHomeNotices(churchId);
  }

  Future<List<PopupNotice>> loadPopupNotices() async {
    final churchId = activeMembership?.church.id;
    if (churchId == null ||
        !has(AppPermission.popupNoticeManage) ||
        popupNoticeRepository == null)
      return const [];
    return popupNoticeRepository!.list(churchId);
  }

  Future<PopupNotice> savePopupNotice(PopupNoticeDraft draft, {String? id}) {
    final churchId = activeMembership!.church.id;
    return id == null
        ? popupNoticeRepository!.create(churchId, draft)
        : popupNoticeRepository!.update(churchId, id, draft);
  }

  Future<void> deletePopupNotice(String id) =>
      popupNoticeRepository!.delete(activeMembership!.church.id, id);
  Future<PopupNotice> setPopupNoticeActive(String id, bool value) =>
      popupNoticeRepository!.setActive(activeMembership!.church.id, id, value);
  Future<PopupNotice> uploadPopupImage(
    String id,
    List<int> bytes,
    String filename,
  ) => popupNoticeRepository!.uploadImage(
    activeMembership!.church.id,
    id,
    bytes,
    filename,
  );
  Future<PopupNotice> removePopupImage(String id) =>
      popupNoticeRepository!.removeImage(activeMembership!.church.id, id);
  Future<List<int>> popupImageBytes(String path) =>
      popupNoticeRepository!.imageBytes(path);
}
