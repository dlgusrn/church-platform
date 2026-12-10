import 'package:church_app/core/permission/app_permission.dart';
import 'package:church_app/core/permission/app_role.dart';
import 'package:church_app/core/permission/role_repository.dart';
import 'package:church_app/features/church/presentation/role_admin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Roles implements ManagedRoleRepository {
  final items = <AppRole>[
    const AppRole(
      id: '1',
      name: '성도',
      isSystem: true,
      defaultPermissions: {
        AppPermission.noticeView,
        AppPermission.churchManage,
      },
    ),
  ];

  @override
  Future<List<AppRole>> getRoles(String churchId) async => [...items];

  @override
  Future<void> saveRole(
    String churchId,
    String? id,
    String name,
    Set<AppPermission> permissions,
  ) async {
    items.removeWhere((r) => r.id == id);
    items.add(
      AppRole(id: id ?? '2', name: name, defaultPermissions: {...permissions}),
    );
  }

  @override
  Future<void> deleteRole(String churchId, String id) async =>
      items.removeWhere((r) => r.id == id);
}

Widget screen(_Roles repo, {bool manage = true}) => MaterialApp(
  home: RoleAdminScreen(
    repository: repo,
    churchId: 'one',
    churchName: '하늘문교회',
    ownRoleId: '1',
    allowed: {
      AppPermission.roleView,
      if (manage) AppPermission.roleManage,
      AppPermission.noticeView,
      AppPermission.liveManage,
    },
  ),
);

void main() {
  testWidgets('조회 전용은 추가와 복사 없이 기본 권한을 확인한다', (tester) async {
    await tester.pumpWidget(screen(_Roles(), manage: false));
    await tester.pumpAndSettle();
    expect(find.byTooltip('역할 추가'), findsNothing);
    expect(find.byTooltip('성도 복사'), findsNothing);
    await tester.tap(find.text('성도'));
    await tester.pumpAndSettle();
    expect(find.text('공지 조회'), findsOneWidget);
    expect(find.text('저장'), findsNothing);
  });

  testWidgets('역할 복사, 권한 검색, 수정과 삭제를 목록에 반영한다', (tester) async {
    final repo = _Roles();
    await tester.pumpWidget(screen(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('성도 복사'));
    await tester.pumpAndSettle();
    expect(find.text('교회 관리'), findsNothing);
    await tester.enterText(find.byType(TextFormField), '방송팀');
    await tester.enterText(find.byType(TextField).last, '생방송');
    await tester.pumpAndSettle();
    await tester.tap(find.text('생방송 관리'));
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(repo.items.last.defaultPermissions, {
      AppPermission.noticeView,
      AppPermission.liveManage,
    });
    await tester.tap(find.text('방송팀'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '미디어팀');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('변경'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('미디어팀'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('역할 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(find.text('미디어팀'), findsNothing);
    expect(repo.items.single.name, '성도');
  });
}
