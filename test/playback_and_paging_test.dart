import 'package:church_app/features/live/presentation/live_player_screen.dart';
import 'package:church_app/shared/widgets/paged_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LIVE 주소 형식별 영상 ID를 추출한다', () {
    for (final url in [
      'https://www.youtube.com/watch?v=abc-123_X&t=5',
      'https://youtube.com/live/abc-123_X?si=example',
      'https://youtu.be/abc-123_X',
    ]) {
      expect(liveVideoId(url), 'abc-123_X');
    }
    expect(liveVideoId('https://youtube.com/watch?v='), isNull);
    expect(liveVideoId(''), isNull);
  });

  testWidgets('다음 페이지 실패 후 같은 위치부터 재시도한다', (tester) async {
    final offsets = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PagedList<int>(
          fetch: (offset, limit) async {
            offsets.add(offset);
            expect(limit, 21);
            if (offsets.length == 2) throw StateError('일시 오류');
            return List.generate(22, (i) => i).skip(offset).take(limit).toList();
          },
          item: (value) => Text('항목 $value'),
          empty: const Text('없음'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(offsets, [0, 20, 20]);
    expect(find.text('항목 20'), findsOneWidget);
    expect(find.text('항목 21'), findsOneWidget);
  });
}
