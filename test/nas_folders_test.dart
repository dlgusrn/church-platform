import 'package:church_app/core/network/api_client.dart';
import 'package:church_app/shared/widgets/nas_folders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FolderClient extends Fake implements ApiClient {
  FolderClient(this.kind);
  bool denied = false;
  final String kind;
  String get ext => kind == "video" ? "mp4" : "mp3";
  @override
  Uri get baseUri => Uri.parse('https://example.org');
  @override
  Future<dynamic> get(String path) async {
    if (denied) throw const ApiException(statusCode: 403, message: "denied");
    if (path.contains('/search?')) {
      expect(Uri.parse(path).queryParameters['q'], '찬양');
      return {
        'items': [
          {'name': '수정 제목', 'path': '설교/찬양.$ext', 'folder': false},
        ],
      };
    }
    final folder = Uri.parse(path).queryParameters['folder']!;
    if (path.contains('/folder-counts?')) {
      return {
        'pending': false,
        'counts': {'설교 & 찬양': 3},
      };
    }
    final first = Uri.parse(path).queryParameters['offset'] == '0';
    return {
      'items': [
        if (folder.isEmpty)
          {'name': '설교 & 찬양', 'folder': true, 'path': '설교 & 찬양'}
        else if (folder == '설교 & 찬양' && first) ...[
          {'name': '주일.$ext', 'folder': false, 'path': '$folder/주일.$ext'},
          {
            'name': '낮w_김영식',
            'folder': false,
            'path': '$folder/261201낮w_김영식.$ext',
            'recorded_date': '2026-12-01',
          },
        ] else if (!first)
          {
            'name': '261201밤.$ext',
            'folder': false,
            'path': '$folder/261201밤.$ext',
            'recorded_date': '2026-12-01',
          },
      ],
      'next_offset': folder.isNotEmpty && first ? 2 : null,
    };
  }

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body}) async {
    expect(path, '/api/v1/churches/1/nas/$kind/playback-session');
    expect(body?['path'], '설교 & 찬양/주일.$ext');
    return {'token': 'scoped-token'};
  }
}

void main() {
  test('NAS 원본 날짜, 밑줄, 한글, 여러 마침표를 그대로 유지한다', () {
    for (final stem in [
      '261201기도w',
      '261201낮w_김영식',
      '261201밤w',
      '261202낮w_박훈진',
      '261202밤w_임지혜',
      '261203낮w_임지혜',
      '261203밤w',
      '261204밤w_김영식',
      '261205밤w',
      '261206밤w',
      '261206아침w',
      '261207낮w',
      '261207밤w',
      '261208낮w_임지혜',
      '20261208.행사.1',
      '날짜 없는 행사',
    ]) {
      for (final ext in ['mp4', 'mp3', 'M4A']) {
        final path = '1.설교보기/2026년/12/$stem.$ext';
        expect(nasFileName(path), '$stem.$ext');
        expect(nasFileStem(path), stem);
      }
    }
  });

  for (final kind in ['video', 'audio']) {
    testWidgets('$kind 권한 안내와 재시도 버튼을 분리하고 다시 조회한다', (t) async {
      final client = FolderClient(kind)..denied = true;
      await t.pumpWidget(
        MaterialApp(
          home: NasFolders(
            client: client,
            church: '1',
            kind: kind,
            player: (_, _, _) => const SizedBox(),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('열람 권한이 없습니다.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '다시 확인'), findsOneWidget);
      client.denied = false;
      await t.tap(find.text('다시 확인'));
      await t.pumpAndSettle();
      expect(find.text('열람 권한이 없습니다.'), findsNothing);
      expect(find.text('설교 & 찬양'), findsOneWidget);
    });
  }

  for (final kind in ['video', 'audio']) {
    testWidgets('$kind 폴더에서 전체 검색', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: NasFolders(
            client: FolderClient(kind),
            church: '1',
            kind: kind,
            player: (_, _, _) => const SizedBox(),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('전체 검색'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), '찬양');
      await t.tap(find.text('검색'));
      await t.pumpAndSettle();
      expect(
        find.text('찬양.${kind == 'video' ? 'mp4' : 'mp3'}'),
        findsOneWidget,
      );
      expect(find.text('수정 제목'), findsNothing);
    });
  }
  for (final kind in ['video', 'audio']) {
    final ext = kind == 'video' ? 'mp4' : 'mp3';
    testWidgets('$kind 하위 폴더 이동, 재생 인증, 뒤로 가기', (tester) async {
      late Future<MediaSource> Function() play;
      await tester.pumpWidget(
        MaterialApp(
          home: NasFolders(
            client: FolderClient(kind),
            church: '1',
            kind: kind,
            player: (path, title, source) {
              expect(path, '설교 & 찬양/주일.$ext');
              play = source;
              return const Text('재생');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(kind == 'video' ? '영상 3개' : '음성 3개'), findsOneWidget);
      await tester.tap(find.text('설교 & 찬양'));
      await tester.pumpAndSettle();
      expect(find.text('261201낮w_김영식.$ext'), findsOneWidget);
      expect(find.text('261201낮w_김영식'), findsOneWidget);
      expect(find.text('20261201'), findsNothing);
      expect(find.text('261201밤.$ext'), findsOneWidget);
      expect(find.text('주일'), findsOneWidget);
      await tester.tap(find.text('주일.$ext'));
      await tester.pumpAndSettle();
      expect(find.text('재생'), findsOneWidget);
      final source = await play();
      expect(source.uri.path, '/api/v1/churches/1/nas/$kind/stream');
      expect(source.uri.toString(), isNot(contains('scoped-token')));
      expect(source.headers['X-Playback-Token'], 'scoped-token');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('주일.$ext'), findsOneWidget);
    });
  }
}
