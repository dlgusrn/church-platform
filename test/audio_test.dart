import 'package:church_app/features/audio/audio_repository.dart';
import 'package:church_app/features/audio/presentation/audio_player.dart';
import 'package:church_app/features/audio/presentation/audio_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class LibraryFake extends Fake implements AudioRepository {
  final rows = <AudioItem>[];
  @override
  Future<NasPage> browse(String church, String folder, int offset) async => (
    items: [
      if (folder.isEmpty)
        {'name': '설교', 'folder': true, 'path': '설교'}
      else
        {'name': '주일.mp3', 'folder': false, 'path': '설교/주일.mp3'},
    ],
    next: null,
  );
  @override
  Future<void> register(String church, String path, int offset) async {
    expect(path, '설교/주일.mp3');
    rows.add(const AudioItem(2, '주일', '', '', false));
  }

  @override
  Future<List<AudioItem>> list(String church, bool manage) async => rows;
  @override
  Future<void> save(String church, AudioItem item) async {
    rows
      ..clear()
      ..add(AudioItem(1, item.title, item.speaker, item.url, item.published));
  }

  @override
  Future<void> remove(String church, int id) async => rows.clear();
}

void main() {
  testWidgets('NAS 폴더를 탐색하고 비공개로 등록한 뒤 주소 없이 수정한다', (t) async {
    final repo = LibraryFake();
    await t.pumpWidget(
      MaterialApp(
        home: AudioLibrary(
          repo: repo,
          church: '1',
          manage: true,
          canBrowse: true,
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.text('NAS 등록'));
    await tap(find.text('설교'));
    await tap(find.text('주일.mp3'));
    await tap(find.text('등록').last);
    expect(find.text('주일'), findsOneWidget);
    expect(find.text('비공개'), findsOneWidget);
    await tap(find.byTooltip('수정'));
    expect(find.text('NAS 음성 파일'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
  });

  test('음성 주소와 재생 시간', () {
    expect(validAudioLink('https://example.org/a.mp3?x=1'), isTrue);
    for (final value in [
      'http://example.org',
      'file:///a',
      'https://u:p@example.org/a',
      'https:///a',
      'bad',
    ]) {
      expect(validAudioLink(value), isFalse);
    }
    expect(audioTime(Duration.zero), '00:00');
    expect(audioTime(const Duration(seconds: 3662)), '1:01:02');
  });
  testWidgets('조회 화면은 등록과 편집을 숨긴다', (t) async {
    final repo = LibraryFake()
      ..rows.add(const AudioItem(1, '설교', '', 'https://example.org/a', true));
    await t.pumpWidget(
      MaterialApp(
        home: AudioLibrary(repo: repo, church: '1', manage: false),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('설교'), findsOneWidget);
    expect(find.text('등록'), findsNothing);
    expect(find.byTooltip('수정'), findsNothing);
  });
  testWidgets('비공개 등록, 공개 전환, 삭제 확인', (t) async {
    final repo = LibraryFake();
    await t.pumpWidget(
      MaterialApp(
        home: AudioLibrary(repo: repo, church: '1', manage: true),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.text('등록'));
    await t.enterText(find.byType(TextFormField).first, '설교');
    await t.enterText(
      find.byType(TextFormField).last,
      'https://example.org/a.mp3',
    );
    await tap(find.text('저장'));
    expect(find.text('비공개'), findsOneWidget);
    await tap(find.byTooltip('수정'));
    await tap(find.text('교회에 공개'));
    await tap(find.text('저장'));
    expect(find.text('공개'), findsOneWidget);
    await tap(find.byTooltip('수정'));
    await tap(find.text('삭제'));
    await tap(find.text('삭제').last);
    expect(find.text('등록된 음성이 없습니다.'), findsOneWidget);
  });
}
