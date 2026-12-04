import 'package:church_app/features/notifications/notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Inbox extends Fake implements Notifications {
  bool ready = false, on = false;
  int? opened;
  final items = <Map<String, dynamic>>[];
  @override
  String get platform => 'ios';
  @override
  Future<bool> enabled() async => on;
  @override
  Future<void> enable() async {
    on = true;
  }

  @override
  Future<void> disable() async {
    on = false;
  }

  @override
  Future<Map<String, dynamic>> inbox() async => {'ios': ready, 'items': items};
  @override
  Future<String?> read(int id) async {
    opened = id;
    return '공지 본문';
  }
}

void main() {
  testWidgets('발송 설정 없이도 알림함을 열고 공지 내용을 읽는다', (tester) async {
    final service = _Inbox();
    await tester.pumpWidget(MaterialApp(home: InboxScreen(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('받은 알림이 없습니다.'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    service.items.add({
      'id': 7,
      'church': '하늘문교회',
      'kind': 'notice',
      'title': '새 공지사항',
      'body': '예배 안내',
      'created_at': '2026-12-05T00:00:00Z',
      'read': false,
    });
    await tester.tap(find.byTooltip('새로고침'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.circle), findsOneWidget);
    await tester.tap(find.textContaining('예배 안내'));
    await tester.pumpAndSettle();
    expect(service.opened, 7);
    expect(find.textContaining('공지 본문'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.circle), findsNothing);
  });

  testWidgets('발송 가능한 기기에서 수신을 켜고 끈다', (tester) async {
    final service = _Inbox()..ready = true;
    await tester.pumpWidget(MaterialApp(home: InboxScreen(service: service)));
    await tester.pumpAndSettle();
    for (final value in [true, false]) {
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(service.on, value);
    }
  });
}
