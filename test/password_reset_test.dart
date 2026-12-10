import 'package:church_app/core/auth/auth_repository.dart';
import 'package:church_app/features/auth/presentation/password_reset_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Reset implements PasswordResetRepository {
  int issued = 0;
  int completed = 0;
  @override
  Future<String> issueReset(
    String identifier,
    String name,
    String currentPassword,
  ) async {
    expect(identifier, 'member@example.com');
    expect(name, '회원');
    expect(currentPassword, 'admin-test');
    issued++;
    return 'TEST-CODE';
  }

  @override
  Future<void> completeReset(
    String identifier,
    String code,
    String newPassword,
  ) async {
    expect(identifier, 'member@example.com');
    expect(code, 'TEST-CODE');
    expect(newPassword, 'new-password');
    completed++;
  }
}

void main() {
  testWidgets('회원 정보가 채워지고 관리자 비밀번호를 입력해야 발급된다', (tester) async {
    final repo = _Reset();
    await tester.pumpWidget(
      MaterialApp(
        home: PasswordResetScreen(
          repository: repo,
          issue: true,
          identifier: 'member@example.com',
          name: '회원',
        ),
      ),
    );
    await tester.tap(find.text('초기화 코드 발급'));
    await tester.pump();
    expect(repo.issued, 0);
    await tester.enterText(find.byType(TextFormField).last, 'admin-test');
    await tester.tap(find.text('초기화 코드 발급'));
    await tester.pumpAndSettle();
    expect(repo.issued, 1);
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('확인 비밀번호가 일치하면 변경하고 로그인으로 돌아간다', (tester) async {
    final repo = _Reset();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (_) => PasswordResetScreen(repository: repo),
                ),
              ),
              child: const Text('로그인 화면'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('로그인 화면'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    final values = ['member@example.com', 'TEST-CODE', 'new-password', 'wrong'];
    for (var i = 0; i < values.length; i++) {
      await tester.enterText(fields.at(i), values[i]);
    }
    await tester.ensureVisible(find.text('비밀번호 변경'));
    await tester.tap(find.text('비밀번호 변경'));
    await tester.pumpAndSettle();
    expect(repo.completed, 0);
    expect(find.text('비밀번호가 일치하지 않습니다.'), findsOneWidget);
    await tester.enterText(fields.last, 'new-password');
    await tester.ensureVisible(find.text('비밀번호 변경'));
    await tester.tap(find.text('비밀번호 변경'));
    await tester.pumpAndSettle();
    expect(repo.completed, 1);
    expect(find.text('로그인 화면'), findsOneWidget);
  });
}
