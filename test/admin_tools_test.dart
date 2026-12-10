import 'dart:convert';

import 'package:church_app/core/network/token_store.dart';
import 'package:church_app/core/permission/app_permission.dart';
import 'package:church_app/features/church/presentation/admin_tools.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'api_integration_layer_test.dart'
    show FakeHttpTransport, apiClient, jsonResponse;

Widget screen(FakeHttpTransport transport, bool history) => MaterialApp(
  home: AdminToolScreen(
    client: apiClient(transport, MemoryTokenStore()..accessToken = 'access'),
    churchId: '3',
    churchName: '교회',
    allowed: AppPermission.values.toSet(),
    history: history,
  ),
);

void main() {
  testWidgets('교회 이력은 한국 시간과 대상 표시', (tester) async {
    final http = FakeHttpTransport([
      jsonResponse(200, [
        {
          'actor': '담당',
          'resource': 'worship_schedules',
          'target_id': 4,
          'action': '삭제',
          'created_at': '2026-12-07T18:14:00Z',
        },
      ]),
    ]);
    await tester.pumpWidget(screen(http, true));
    await tester.pumpAndSettle();
    expect(http.requests.single.uri.path, '/api/v1/churches/3/admin-events');
    expect(find.text('2026-12-08 03:14'), findsOneWidget);
    expect(find.text('일정 #4'), findsOneWidget);
  });
  testWidgets('관리자 등록은 비밀번호 확인 후 선택한 교회와 등급으로 요청', (tester) async {
    final http = FakeHttpTransport([
      jsonResponse(200, [
        {
          'id': 7,
          'name': '4등급',
          'permissions': ['live.monitor'],
        },
      ]),
      jsonResponse(409, {'detail': '중복'}),
    ]);
    await tester.pumpWidget(screen(http, false));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    for (final (i, value) in [
      '담당',
      'a@example.org',
      'password',
      'wrong',
    ].indexed) {
      await tester.enterText(fields.at(i), value);
    }
    await tester.tap(find.text('등급').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('4등급').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('등록'));
    await tester.pumpAndSettle();
    expect(http.requests.length, 1);
    await tester.enterText(fields.at(3), 'password');
    await tester.ensureVisible(find.text('등록'));
    await tester.tap(find.text('등록'));
    await tester.pumpAndSettle();
    expect(http.requests.last.uri.path, '/api/v1/churches/3/administrators');
    final body = jsonDecode(http.requests.last.body!);
    expect(body['role_id'], 7);
    expect(body['denied_permissions'], isEmpty);
    expect(body['account']['email'], 'a@example.org');
  });
}
