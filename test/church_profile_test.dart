import 'package:church_app/core/network/api_model_mapper.dart';
import 'package:church_app/features/church/data/church_repository.dart';
import 'package:church_app/features/church/presentation/church_profile_screen.dart';
import 'package:church_app/shared/models/church.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Directory extends Fake implements ManagedChurchRepository {
  _Directory(this.manage, this.createAllowed);
  final bool createAllowed;
  final bool manage;
  ChurchProfile profile = const ChurchProfile(name: '기존 교회', address: '청주');
  ChurchProfile? created;
  int refreshes = 0;

  @override
  Future<ChurchDetail> detail(String churchId) async => ChurchDetail(
    church: Church(id: churchId, name: profile.name),
    profile: profile,
    canEdit: manage,
    canCreate: createAllowed,
  );

  @override
  Future<Church> save(
    String churchId,
    ChurchProfile value, {
    required bool create,
  }) async {
    if (create) {
      created = value;
    } else {
      profile = value;
    }
    return Church(id: create ? '2' : churchId, name: value.name);
  }
}

Future<_Directory> open(
  WidgetTester tester,
  bool manage, {
  bool platform = false,
}) async {
  final repo = _Directory(manage, platform);
  await tester.pumpWidget(
    MaterialApp(
      home: ChurchProfileScreen(
        churchId: '1',
        repository: repo,
        onSaved: () async {
          repo.refreshes++;
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Future<void> tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  test('최상위 권한은 서버에서 명시한 경우에만 유지한다', () {
    expect(ApiModelMapper.user({'id': 1}).isPlatformAdmin, isFalse);
    final admin = ApiModelMapper.user({'id': 1, 'is_platform_admin': true});
    expect(admin.copyWith().isPlatformAdmin, isTrue);
  });

  testWidgets('교회 관리자는 수정만 가능하다', (tester) async {
    await open(tester, true);
    expect(find.text('교회 정보 수정'), findsOneWidget);
    expect(find.text('새 교회 등록'), findsNothing);
  });

  testWidgets('일반 회원은 정보만 조회한다', (tester) async {
    await open(tester, false);
    expect(find.text('기존 교회'), findsOneWidget);
    expect(find.text('교회 정보 수정'), findsNothing);
    expect(find.text('새 교회 등록'), findsNothing);
  });

  testWidgets('교회명을 수정한 뒤 최신 정보를 표시한다', (tester) async {
    final repo = await open(tester, true);
    await tap(tester, '교회 정보 수정');
    await tester.enterText(find.byType(TextFormField).first, ' 변경 교회 ');
    await tap(tester, '저장');
    expect(find.text('변경 교회'), findsOneWidget);
    expect(repo.profile.address, '청주');
    expect(repo.refreshes, 1);
  });

  testWidgets('신규 등록은 빈 양식으로 시작하며 기존 교회를 유지한다', (tester) async {
    final repo = await open(tester, true, platform: true);
    await tap(tester, '새 교회 등록');
    await tap(tester, '등록');
    expect(repo.created, isNull);
    await tester.enterText(find.byType(TextFormField).first, '새 교회');
    await tap(tester, '등록');
    expect(repo.created?.name, '새 교회');
    expect(repo.created?.address, isNull);
    expect(repo.profile.name, '기존 교회');
    expect(repo.refreshes, 1);
  });
}
