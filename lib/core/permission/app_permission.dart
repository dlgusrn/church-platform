enum AppPermission {
  liveAccess('live.access', '생방송시청(기존)'),
  liveMonitor('live.monitor', '방송 및 접속자 보기'),
  liveManage('live.manage', '생방송 관리'),
  vodView('vod.view', '다시보기 시청'),
  mediaVideoView('media.video.view', '영상 조회'),
  mediaVideoDownload('media.video.download', '영상 다운로드'),
  mediaVideoManage('media.video.manage', '영상 관리'),
  mediaAudioManage('media.audio.manage', '음성 관리'),
  mediaAudioView('media.audio.view', '음성 조회'),
  mediaAudioDownload('media.audio.download', '음성 다운로드'),
  noticeView('notice.view', '공지 조회'),
  noticeCreate('notice.create', '공지 작성'),
  noticeUpdate('notice.update', '공지 수정'),
  noticeDelete('notice.delete', '공지 삭제'),
  popupNoticeManage('popup_notice.manage', '팝업공지 관리'),
  scheduleView('schedule.view', '예배일정 조회'),
  scheduleManage('schedule.manage', '예배일정 관리'),
  expenseView('expense.view', '지출결의 조회'),
  expenseCreate('expense.create', '지출결의 작성'),
  expenseUpdate('expense.update', '지출결의 수정'),
  expenseApprove('expense.approve', '지출결의 승인'),
  approvalView('approval.view', '결재 조회'),
  approvalCreate('approval.create', '결재 작성'),
  approvalApprove('approval.approve', '결재 승인'),
  attendanceView('attendance.view', '근태 조회'),
  attendanceManage('attendance.manage', '근태 관리'),
  documentView('document.view', '문서 조회'),
  documentCreate('document.create', '문서 작성'),
  documentManage('document.manage', '문서 관리'),
  memberView('member.view', '회원 조회'),
  memberManage('member.manage', '회원 관리'),
  roleView('role.view', '역할 조회'),
  roleManage('role.manage', '역할 관리'),
  permissionManage('permission.manage', '권한 관리'),
  churchManage('church.manage', '교회 관리');

  const AppPermission(this.code, this.label);
  final String label;
  final String code;

  static AppPermission? fromCode(String code) {
    for (final permission in values) {
      if (permission.code == code) return permission;
    }
    return null;
  }

  static Set<AppPermission> parseCodes(Iterable<dynamic> codes) {
    final result = <AppPermission>{};
    for (final code in codes) {
      if (code is! String) continue;
      final permission = fromCode(code);
      if (permission != null) result.add(permission);
    }
    return result;
  }
}

const videoNavigationPermissions = {
  AppPermission.mediaVideoView,
};
const expensePermissions = {
  AppPermission.expenseView,
  AppPermission.expenseCreate,
  AppPermission.expenseUpdate,
  AppPermission.expenseApprove,
};
// Read-only notices are available from Home and More.
const workNavigationPermissions = {
  AppPermission.noticeCreate,
  AppPermission.noticeUpdate,
  AppPermission.noticeDelete,
  AppPermission.scheduleView,
  AppPermission.scheduleManage,
  ...expensePermissions,
  AppPermission.approvalView,
  AppPermission.approvalCreate,
  AppPermission.approvalApprove,
  AppPermission.attendanceView,
  AppPermission.attendanceManage,
  AppPermission.documentView,
  AppPermission.documentCreate,
  AppPermission.documentManage,
};
