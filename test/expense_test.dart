import 'package:church_app/features/work/expenses/expense_repository.dart';
import 'package:church_app/features/work/expenses/expense_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class Repo extends Fake implements ExpenseRepository {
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
