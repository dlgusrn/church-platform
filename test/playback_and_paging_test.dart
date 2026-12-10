import 'package:church_app/features/live/domain/live_video_id.dart';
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
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedList<int>(
            itemId: (value) => value,
            fetch: (offset, limit) async {
              offsets.add(offset);
              expect(limit, 21);
              if (offsets.length == 2) throw StateError('일시 오류');
              return List.generate(
                22,
                (i) => i,
              ).skip(offset).take(limit).toList();
            },
            item: (value) => Text('항목 $value'),
            empty: const Text('없음'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(offsets, [0, 20, 20]);
    expect(find.text('항목 20'), findsOneWidget);
    expect(find.text('항목 21'), findsOneWidget);
  });

  for (final count in [0, 20, 21, 40, 41]) {
    testWidgets('목록 $count건을 중복 없이 끝까지 조회한다', (tester) async {
      final offsets = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PagedList<int>(
              itemId: (value) => value,
              fetch: (offset, limit) async {
                offsets.add(offset);
                return List.generate(
                  count,
                  (i) => i,
                ).skip(offset).take(limit).toList();
              },
              item: (value) => SizedBox(height: 8, child: Text('$value')),
              empty: const Text('없음'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(offsets, [0, if (count > 20) 20, if (count > 40) 40]);
      expect(find.text('없음'), count == 0 ? findsOneWidget : findsNothing);
      for (var i = 0; i < count; i++) {
        expect(find.text('$i'), findsOneWidget);
      }
    });
  }

  testWidgets('구버전 서버가 21건을 반복 반환해도 한 번씩만 표시한다', (tester) async {
    final offsets = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedList<Map<String, int>>(
            itemId: (row) => row['id']!,
            fetch: (offset, limit) async {
              offsets.add(offset);
              if (offsets.length > 2) throw StateError('반복 조회');
              return List.generate(21, (i) => {'id': i});
            },
            item: (row) => Text(row['id'].toString()),
            empty: const Text('없음'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(offsets, [0, 20]);
    for (var i = 0; i < 21; i++) {
      expect(find.text('$i'), findsOneWidget);
    }
  });
}
