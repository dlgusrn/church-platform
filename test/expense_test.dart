import 'package:church_app/features/work/expenses/expense_print.dart';
import 'package:church_app/features/work/expenses/expense_reports.dart';
import 'package:church_app/features/work/expenses/expense_repository.dart';
import 'package:church_app/features/work/expenses/expense_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class Repo extends Fake implements ExpenseRepository {
  @override
  Future<List<Json>> categories(String church) async => [];
  @override
  Future<Json> monthly(String church, DateTime month) async => {
    'scope': 'mine',
    'count': 1,
    'total': 12000,
    'categories': {'간식비': 12000},
  };
  Json? doc;
  bool awaitingOnly = false;
  @override
  Future<List<Json>> list(
    String church,
    bool inbox, {
    int? before,
    bool awaiting = false,
  }) async {
    awaitingOnly = awaiting;
    return [if (doc != null) doc!];
  }

  @override
  Future<Json> save(String church, Json? original, Json body) async => doc = {
    ...body,
    'id': 1,
    'version': 1,
    'author_name': '작성자',
    'total': 45000,
    'status': 'draft',
    'history': [],
    'actions': ['edit', 'submit'],
  };
  @override
  Future<Json> decide(
    String church,
    Json row,
    String action,
    String comment,
  ) async => doc = {
    ...row,
    'status': action == 'submit' ? 'pending' : 'rejected',
    'actions': <String>[],
    'history': [
      {
        'action': action,
        'actor': '담당자',
        'comment': comment,
        'at': '2026-12-05T00:00:00Z',
        'total': 45000,
      },
    ],
  };
}

void main() {
  test('출력 양식에 한글, 금액, 영수증을 포함하고 사용자 HTML을 이스케이프한다', () {
    final html = expenseHtml(
      {
        'title': '<script>',
        'church_name': '하늘문',
        'id': 1,
        'status': 'approved',
        'items': [
          {'description': 'A&B', 'amount': 12000, 'category': '간식비'},
        ],
        'total': 12000,
        'history': [],
      },
      ['YWJj'],
    );
    expect(html, contains('하늘문'));
    expect(html, contains('12,000원'));
    expect(html, contains('A&amp;B'));
    expect(html, isNot(contains('<script>')));
    expect(html, contains('data:image/jpeg;base64,YWJj'));
  });
  testWidgets('월별 개인 통계와 항목 관리 권한', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: ExpenseReport(repo: Repo(), church: '1', manage: false),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('간식비'), findsOneWidget);
    expect(find.textContaining('내 지출'), findsOneWidget);
    expect(find.text('교회 지출 항목 관리'), findsNothing);
    await t.tap(find.byTooltip('이전 달'));
    await t.pumpAndSettle();
    final now = DateTime.now(), prev = DateTime(now.year, now.month - 1);
    expect(find.text('${prev.year}년 ${prev.month}월'), findsOneWidget);
  });
  testWidgets('승인 문서는 영수증과 출력만 노출하고 첨부와 제외는 숨긴다', (t) async {
    final repo = Repo();
    final row = await repo.save('1', null, {
      'title': '식비',
      'spent_on': '2026-12-05',
      'department': '',
      'note': '',
      'items': [],
    });
    row.addAll({
      'status': 'approved',
      'actions': [],
      'receipts': [7],
    });
    await t.pumpWidget(
      MaterialApp(
        home: ExpenseDetail(repo: repo, church: '1', initial: row),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('영수증 1'), findsOneWidget);
    expect(find.byTooltip('PDF 출력'), findsOneWidget);
    expect(find.text('영수증 첨부'), findsNothing);
    expect(find.byTooltip('영수증 제외'), findsNothing);
  });

  test('원화 합계 표시', () {
    expect(won(0), '0원');
    expect(won(123456789), '123,456,789원');
  });
  testWidgets('여러 항목 합산, 저장 후 별도 상신', (t) async {
    final repo = Repo();
    await t.pumpWidget(
      MaterialApp(
        home: ExpenseList(repo: repo, church: '1', inbox: false, create: true),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.text('작성'));
    final fields = find.byType(TextFormField);
    await t.enterText(fields.at(0), '행사비');
    await t.enterText(fields.at(2), '간식');
    await t.enterText(fields.at(3), '15000');
    await tap(find.text('항목 추가'));
    await t.enterText(fields.at(4), '재료');
    await t.enterText(fields.at(5), '30000');
    await t.pump();
    expect(find.text('합계  45,000원'), findsOneWidget);
    await tap(find.text('임시저장'));
    expect(repo.doc!['status'], 'draft');
    expect(repo.doc!['items'], hasLength(2));
    await tap(find.text('상신'));
    await tap(find.text('상신').last);
    expect(repo.doc!['status'], 'pending');
    expect(find.textContaining('결재 대기'), findsOneWidget);
  });
  testWidgets('내 결재 대기 필터와 반려 사유 필수 검사', (t) async {
    final repo = Repo();
    await repo.save('1', null, {
      'title': '행사비',
      'spent_on': '2026-12-05',
      'department': '',
      'note': '',
      'items': [],
    });
    repo.doc!.addAll({
      'status': 'pending',
      'actions': ['approve', 'reject'],
    });
    await t.pumpWidget(
      MaterialApp(
        home: ExpenseList(
          repo: repo,
          church: '1',
          inbox: true,
          create: false,
          approver: true,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('내 결재 대기'));
    await t.pumpAndSettle();
    expect(repo.awaitingOnly, isTrue);
    await t.tap(find.text('행사비'));
    await t.pumpAndSettle();
    await t.tap(find.text('반려'));
    await t.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, '반려').last;
    expect(t.widget<FilledButton>(button).onPressed, isNull);
    await t.enterText(find.byType(TextField), '증빙 확인');
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.textContaining('증빙 확인'), findsOneWidget);
  });
}
