import 'package:church_app/shared/models/notice_audience.dart';
import 'package:church_app/shared/widgets/notice_period.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('전체와 특정 교회는 API 왕복 후에도 구분된다', () {
    for (final ids in [
      <String>{},
      {'1'},
      {'1', '2'},
    ]) {
      final body = NoticeAudience(ids).toJson();
      expect(body['all_churches'], ids.isEmpty);
      expect(NoticeAudience.fromJson(body).churchIds, ids);
    }
  });

  test('잘못된 빈 목록을 전체 대상으로 해석하지 않는다', () {
    expect(
      () => NoticeAudience.fromJson({'church_ids': []}),
      throwsFormatException,
    );
  });

  test('노출 일시는 기기 시간 기준으로 자정과 정오를 구분한다', () {
    expect(
      noticeDateTime(DateTime(2026, 12, 5).toUtc()),
      '2026.12.05 AM 12:00',
    );
    expect(noticeDateTime(DateTime(2026, 12, 5, 12)), '2026.12.05 PM 12:00');
    expect(noticeDateTime(DateTime(2026, 12, 5, 19, 5)), '2026.12.05 PM 07:05');
  });
}
