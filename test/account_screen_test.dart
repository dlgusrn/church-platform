import 'package:church_app/core/auth/auth_repository.dart';
import 'package:church_app/core/network/api_client.dart';
import 'package:church_app/features/auth/presentation/account_screen.dart';
import 'package:church_app/shared/models/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const user = AppUser(
  id: '1',
  name: '회원',
  loginId: 'a@example.com',
  email: 'a@example.com',
  memberships: [],
);

class _Account extends Fake implements AccountRepository {
  AppUser? saved;
  bool changed = false;
  bool signedOut = false;

  @override
  Future<AppUser> updateProfile({
    required String name,
    required String? email,
    required String? phone,
    required String currentPassword,
  }) async => AppUser(
    id: '1',
    name: name,
    email: email,
    phone: phone,
    loginId: email ?? phone!,
    memberships: [],
  );

  @override
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    if (currentPassword != 'original')
      throw const ApiException(statusCode: 403, message: '현재 비밀번호가 올바르지 않습니다.');
    changed = true;
  }
}

Future<_Account> open(WidgetTester tester, bool password) async {
  final repo = _Account();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => AccountScreen(
                  user: user,
                  repository: repo,
                  password: password,
                  onProfile: (v) => repo.saved = v,
                  onPasswordChanged: () async {
                    repo.signedOut = true;
                  },
                ),
              ),
            ),
            child: const Text('열기'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('열기'));
  await tester.pumpAndSettle();
  return repo;
}

Future<void> submit(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('연락처 하나를 유지하고 변경된 이름과 휴대전화를 반영한다', (tester) async {
    final repo = await open(tester, false);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), ' 새 이름 ');
    await tester.enterText(fields.at(1), '');
    await tester.enterText(fields.at(3), 'original');
    await submit(tester, '저장');
    expect(repo.saved, isNull);
    expect(find.text('이메일 또는 휴대전화 번호가 필요합니다.'), findsOneWidget);
    await tester.enterText(fields.at(2), '01012345678');
    await submit(tester, '저장');
    expect(repo.saved!.name, '새 이름');
    expect(repo.saved!.email, isNull);
    expect(repo.saved!.phone, '01012345678');
  });
  testWidgets('불일치와 현재 비밀번호 오류는 화면을 유지하고 성공할 때만 로그아웃한다', (tester) async {
    final repo = await open(tester, true);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'incorrect');
    await tester.enterText(fields.at(1), 'replacement');
    await tester.enterText(fields.at(2), 'other');
    await submit(tester, '변경 후 다시 로그인');
    expect(find.text('새 비밀번호가 일치하지 않습니다.'), findsOneWidget);
    await tester.enterText(fields.at(2), 'replacement');
    await submit(tester, '변경 후 다시 로그인');
    expect(find.text('현재 비밀번호가 올바르지 않습니다.'), findsOneWidget);
    expect(repo.signedOut, isFalse);
    await tester.enterText(fields.at(0), 'original');
    await submit(tester, '변경 후 다시 로그인');
    expect(repo.changed, isTrue);
    expect(repo.signedOut, isTrue);
    expect(find.text('열기'), findsOneWidget);
  });
}
