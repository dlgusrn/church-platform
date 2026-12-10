import 'package:church_app/shared/widgets/paged_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('공지 자동 갱신은 오류 시 기존 내용을 유지하고 삭제도 반영한다', (tester) async {
    var rows = <String>[];
    var offline = false;
    const tick = Duration(seconds: 30);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedList<String>(
            refreshInterval: tick,
            fetch: (_, _) async {
              if (offline) throw StateError('offline');
              return rows;
            },
            itemId: (s) => s,
            item: Text.new,
            empty: const Text('없음'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('없음'), findsOneWidget);
    rows = ['새 공지'];
    await tester.pump(tick);
    await tester.pumpAndSettle();
    expect(find.text('새 공지'), findsOneWidget);
    offline = true;
    await tester.pump(tick);
    expect(find.text('새 공지'), findsOneWidget);
    offline = false;
    rows = [];
    await tester.pump(tick);
    await tester.pumpAndSettle();
    expect(find.text('없음'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
