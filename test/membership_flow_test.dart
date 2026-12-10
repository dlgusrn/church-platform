import 'package:church_app/core/auth/last_church_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:church_app/app/app_state.dart';
import 'package:church_app/app/app_scope.dart';
import 'package:church_app/app/app.dart';
import 'package:church_app/core/auth/auth_repository.dart';
import 'package:church_app/core/auth/mock_auth_repository.dart';
import 'package:church_app/core/mock/mock_app_data_store.dart';
import 'package:church_app/core/navigation/app_destination.dart';
import 'package:church_app/core/permission/app_permission.dart';
import 'package:church_app/core/permission/effective_permission.dart';
import 'package:church_app/core/permission/mock_role_repository.dart';
import 'package:church_app/features/church/presentation/membership_admin_screen.dart';
import 'package:church_app/features/church/data/membership_repository.dart';
import 'package:church_app/features/church/data/mock_church_repository.dart';
import 'package:church_app/features/church/data/mock_membership_repository.dart';
import 'package:church_app/features/home/data/mock_home_repository.dart';
import 'package:church_app/features/home/domain/home_models.dart';
import 'package:church_app/features/live/data/mock_live_access_service.dart';
import 'package:church_app/features/notices/data/mock_notice_repository.dart';
import 'package:church_app/features/more/presentation/more_screen.dart';
import 'package:church_app/shared/models/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class CountingHomeRepository extends MockHomeRepository {
  int homeLoadCount = 0;

  @override
  Future<HomeContent> getHomeContent(
    String churchId, {
    bool includeSchedules = true,
  }) {
    homeLoadCount++;
    return super.getHomeContent(churchId, includeSchedules: includeSchedules);
  }
}

class _RetryAuth extends MockAuthRepository {
  _RetryAuth(super.store);
  int attempts = 0;

  @override
  Future<AppUser?> restoreSession() async {
    if (++attempts == 1) throw AuthException('일시적인 연결 오류');
    return store.userById('user-a');
  }
}

class RestoringMockAuthRepository extends MockAuthRepository {
  RestoringMockAuthRepository(super.store, this.userId);

  final String userId;

  @override
  Future<AppUser?> restoreSession() async => store.userById(userId);
}

({AppState state, MockAppDataStore store, CountingHomeRepository home})
createFixture() {
  final store = MockAppDataStore();
  final home = CountingHomeRepository();
  return (
    store: store,
    home: home,
    state: AppState(
      authRepository: MockAuthRepository(store),
      churchRepository: MockChurchRepository(store),
      membershipRepository: MockMembershipRepository(store),
      roleRepository: MockRoleRepository(store),
      homeRepository: home,
      liveAccessService: home.liveAccess,
      noticeRepository: MockNoticeRepository(),
    ),
  );
}

void main() {
  testWidgets('복원 실패 화면에서 재시도하면 로그인 입력 없이 교회 선택으로 이동한다', (tester) async {
    final store = MockAppDataStore();
    final auth = _RetryAuth(store);
    final home = CountingHomeRepository();
    final state = AppState(
      authRepository: auth,
      churchRepository: MockChurchRepository(store),
      membershipRepository: MockMembershipRepository(store),
      roleRepository: MockRoleRepository(store),
      homeRepository: home,
      liveAccessService: home.liveAccess,
      noticeRepository: MockNoticeRepository(),
    );
    await state.restoreSession();
    await tester.pumpWidget(ChurchApp(appState: state));
    await tester.pumpAndSettle();
    expect(find.text('일시적인 연결 오류'), findsOneWidget);
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(auth.attempts, 2);
    expect(state.status, AppSessionStatus.selectingChurch);
    expect(state.currentUser?.id, 'user-a');
  });

  test('자동 로그인은 마지막 승인 교회를 복원하고 다른 계정과 서버를 구분한다', () async {
    SharedPreferences.setMockInitialValues({});
    const last = LastChurchStore('local');
    final store = MockAppDataStore();
    AppState launch() {
      final home = CountingHomeRepository();
      return AppState(
        authRepository: RestoringMockAuthRepository(store, 'user-a'),
        lastChurchStore: last,
        churchRepository: MockChurchRepository(store),
        membershipRepository: MockMembershipRepository(store),
        roleRepository: MockRoleRepository(store),
        homeRepository: home,
        liveAccessService: home.liveAccess,
        noticeRepository: MockNoticeRepository(),
      );
    }
    final first = launch();
    await first.restoreSession();
    expect(first.status, AppSessionStatus.selectingChurch);
    final selected = first.currentUser!.approvedMemberships.last;
    await first.activateChurch(selected);
    final next = launch();
    await next.restoreSession();
    expect(next.status, AppSessionStatus.authenticated);
    expect(next.activeMembership?.id, selected.id);
    expect(await last.read('user-c'), isNull);
    expect(await const LastChurchStore('other').read('user-a'), isNull);
    await last.remember('user-a', 'no-longer-approved');
    final fallback = launch();
    await fallback.restoreSession();
    expect(fallback.status, AppSessionStatus.selectingChurch);
    expect(fallback.activeMembership, isNull);
  });

  testWidgets('소속 해제는 확인 후에만 처리하고 검색 목록을 갱신한다', (tester) async {
    final f = createFixture();
    final admin = f.store.userById('user-c')!;
    f.state
      ..currentUser = admin
      ..activeMembership = admin.approvedMemberships.first
      ..status = AppSessionStatus.authenticated;
    for (final permission in [AppPermission.memberView, AppPermission.memberManage]) {
      if (!f.state.has(permission)) f.state.toggleRuntimePermission(permission);
    }
    await tester.pumpWidget(AppScope(
      state: f.state,
      child: const MaterialApp(home: MembershipAdminScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('회원 관리'));
    await tester.pumpAndSettle();
    expect(find.descendant(
      of: find.widgetWithText(ListTile, '직원 관리자 (나)'),
      matching: find.byTooltip('회원 관리 메뉴'),
    ), findsNothing);
    await tester.enterText(find.byType(TextField), 'member@');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    for (final choice in ['취소', '소속 해제']) {
      await tester.tap(find.byTooltip('회원 관리 메뉴'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('소속 해제'));
      await tester.pumpAndSettle();
      expect(find.text('교회 소속 해제'), findsOneWidget);
      expect(f.store.userById('user-b')!.approvedMemberships, isNotEmpty);
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    expect(f.store.userById('user-b')!.approvedMemberships, isEmpty);
    expect(find.byTooltip('회원 관리 메뉴'), findsNothing);
    expect(find.text('member@'), findsOneWidget);
  });

  testWidgets('회원 검색 후 역할 변경 시 개인 권한 유지 및 본인 수정 방지', (tester) async {
    final f = createFixture();
    final admin = f.store.userById('user-c')!;
    f.state
      ..currentUser = admin
      ..activeMembership = admin.approvedMemberships.first
      ..status = AppSessionStatus.authenticated;
    for (final p in [
      AppPermission.memberView,
      AppPermission.memberManage,
      AppPermission.roleView,
      AppPermission.permissionManage,
    ]) {
      f.state.toggleRuntimePermission(p);
    }
    final member = f.store.userById('user-b')!.approvedMemberships.single;
    await f.state.membershipRepository.updatePermissions(
      churchId: member.church.id,
      membershipId: member.id,
      role: MockAppDataStore.memberRole,
      addedPermissions: {AppPermission.noticeCreate},
      excludedPermissions: {AppPermission.vodView},
    );
    await tester.pumpWidget(
      AppScope(
        state: f.state,
        child: const MaterialApp(home: MembershipAdminScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('회원 관리'));
    await tester.pumpAndSettle();
    final own = tester.widget<ListTile>(
      find.widgetWithText(ListTile, '직원 관리자 (나)'),
    );
    expect(own.onTap, isNull);
    await tester.enterText(find.byType(TextField), 'member@');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('직원 관리자 (나)'), findsNothing);
    await tester.tap(find.text('일반 성도'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('성도').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('직원').last);
    await tester.pumpAndSettle();
    final save = find.text('권한 저장');
    await tester.scrollUntilVisible(
      save,
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    final updated = f.store.userById('user-b')!.approvedMemberships.single;
    expect(updated.roleName, '직원');
    expect(updated.addedPermissions, contains(AppPermission.noticeCreate));
    expect(updated.excludedPermissions, contains(AppPermission.vodView));
    expect(find.textContaining('member@church.app\n직원'), findsOneWidget);
    expect(f.state.activeMembership?.userId, admin.id);
  });

  test('홈 새로고침은 로그인 상태에서 변경된 역할과 메뉴 권한을 반영한다', () async {
    final f = createFixture();
    await f.state.signIn(loginId: 'member@church.app', password: 'test1234');
    final member = f.state.activeMembership!;
    for (final role in [
      MockAppDataStore.staffRole,
      MockAppDataStore.memberRole,
    ]) {
      await f.state.membershipRepository.updatePermissions(
        churchId: member.church.id,
        membershipId: member.id,
        role: role,
      );
      await f.state.refreshHomeAndMembership();
      expect(f.state.activeMembership?.roleName, role.name);
      expect(
        f.state.has(AppPermission.scheduleView),
        role == MockAppDataStore.staffRole,
      );
    }
  });

  test('Case 1: 회원가입 후 교회 가입 신청은 pending과 빈 Permission으로 생성된다', () async {
    final fixture = createFixture();
    expect(
      await fixture.state.register(
        name: '가입 테스트',
        loginId: 'join@test.app',
        password: '123456',
      ),
      isTrue,
    );
    expect(fixture.state.status, AppSessionStatus.selectingJoinChurch);
    final membership = await fixture.state.requestJoin(
      fixture.state.churches.first,
      onboarding: true,
    );
    expect(membership?.status, MembershipStatus.pending);
    expect(membership?.role, isNull);
    expect(membership?.effectivePermissions, isEmpty);
    expect(fixture.state.status, AppSessionStatus.approvalPending);
    expect(fixture.home.homeLoadCount, 0);
  });

  test('pending 회원은 승인 여부를 확인해도 Home API를 호출하지 않는다', () async {
    final fixture = createFixture();
    await fixture.state.register(
      name: '승인 대기 테스트',
      loginId: 'pending-check@test.app',
      password: '123456',
    );
    await fixture.state.requestJoin(
      fixture.state.churches.first,
      onboarding: true,
    );

    expect(
      await fixture.state.checkPendingMembershipApproval(),
      PendingMembershipCheckResult.pending,
    );
    expect(fixture.state.status, AppSessionStatus.approvalPending);
    expect(fixture.state.activeMembership, isNull);
    expect(fixture.home.homeLoadCount, 0);
  });

  test('승인된 pending 회원은 권한을 반영하고 Home으로 진입한다', () async {
    final fixture = createFixture();
    await fixture.state.register(
      name: '승인 전환 테스트',
      loginId: 'approved-check@test.app',
      password: '123456',
    );
    final pending = await fixture.state.requestJoin(
      fixture.state.churches.first,
      onboarding: true,
    );
    await MockMembershipRepository(fixture.store).approve(
      churchId: pending!.church.id,
      membershipId: pending.id,
      role: MockAppDataStore.memberRole,
    );

    expect(
      await fixture.state.checkPendingMembershipApproval(),
      PendingMembershipCheckResult.approved,
    );
    expect(fixture.state.status, AppSessionStatus.authenticated);
    expect(fixture.state.activeMembership?.isApproved, isTrue);
    expect(fixture.state.has(AppPermission.liveAccess), isTrue);
    expect(fixture.state.has(AppPermission.vodView), isTrue);
    expect(fixture.home.homeLoadCount, 1);
    expect(
      NavigationPolicy.available(fixture.state.effectivePermissions)
          .map((item) => item.label),
      ['홈', '영상', '음성', '더보기'],
    );
  });

  testWidgets('승인 여부 확인은 pending 화면을 유지하다 승인 후 MainShell로 전환한다', (
    tester,
  ) async {
    final fixture = createFixture();
    // Registration uses a real delay in the mock. Finish setup outside the
    // widget clock so the test does not depend on the simulated latency.
    final registered = await tester.runAsync(
      () => fixture.state.register(
        name: '승인 화면 테스트',
        loginId: 'approval-screen@test.app',
        password: '123456',
      ),
    );
    expect(registered, isTrue);
    final pending = await fixture.state.requestJoin(
      fixture.state.churches.first,
      onboarding: true,
    );

    await tester.pumpWidget(ChurchApp(appState: fixture.state));
    expect(find.text('가입 신청이 완료되었습니다'), findsOneWidget);
    expect(find.text('승인 여부 확인'), findsOneWidget);

    await tester.tap(find.text('승인 여부 확인'));
    await tester.pumpAndSettle();
    expect(find.text('아직 승인 대기 중입니다. 관리자 승인 후 다시 확인해주세요.'), findsOneWidget);
    expect(fixture.state.status, AppSessionStatus.approvalPending);
    expect(fixture.home.homeLoadCount, 0);

    await MockMembershipRepository(fixture.store).approve(
      churchId: pending!.church.id,
      membershipId: pending.id,
      role: MockAppDataStore.memberRole,
    );
    await tester.tap(find.text('승인 여부 확인'));
    await tester.pumpAndSettle();

    expect(fixture.state.status, AppSessionStatus.authenticated);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('홈'), findsOneWidget);
    expect(find.text('영상'), findsOneWidget);
    expect(find.text('더보기'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('승인 대기 중 방송 비밀번호 화면을 열고 신청을 유지한 채 로그아웃한다', (tester) async {
    final fixture = createFixture();
    await tester.runAsync(
      () => fixture.state.register(
        name: '대기 테스트',
        loginId: 'pending-live@test.app',
        password: '123456',
      ),
    );
    final pending = await fixture.state.requestJoin(
      fixture.state.churches.first,
      onboarding: true,
    );
    await fixture.state.liveAccessService.setPassword(
      pending!.church.id,
      '012345',
    );
    await tester.pumpWidget(ChurchApp(appState: fixture.state));
    await tester.tap(find.text('생방송 입장'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('방송 입장'), findsOneWidget);
    expect(fixture.state.activeMembership, isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('로그아웃'));
    await tester.pumpAndSettle();
    expect(fixture.state.status, AppSessionStatus.signedOut);
    expect(
      fixture.store.userById(pending.userId)!.memberships.single.status,
      MembershipStatus.pending,
    );
  });

  for (final status in [LiveBroadcastStatus.ended, LiveBroadcastStatus.live]) {
    testWidgets('승인 대기 중 비밀번호 없는 방송($status)은 입장할 수 없다', (tester) async {
      final fixture = createFixture();
      await tester.runAsync(
        () => fixture.state.register(
          name: '대기 테스트',
          loginId: 'pending-check-live@test.app',
          password: '123456',
        ),
      );
      final church = fixture.state.churches.first;
      await fixture.state.requestJoin(church, onboarding: true);
      final live = (await fixture.home.getLiveBroadcasts(church.id)).single;
      await fixture.home.updateLiveBroadcast(
        church.id,
        live.id,
        LiveBroadcastDraft(
          broadcastDate: live.broadcastDate,
          youtubeUrl: live.youtubeUrl,
          status: status,
          worshipType: live.worshipType,
        ),
      );
      await tester.pumpWidget(ChurchApp(appState: fixture.state));
      await tester.tap(find.text('생방송 입장'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(
        find.text(
          status == LiveBroadcastStatus.ended
              ? '현재 진행 중인 생방송이 없습니다.'
              : '기본 비밀번호가 설정되지 않았습니다. 관리자에게 문의해주세요.',
        ),
        findsOneWidget,
      );
      expect(find.text('방송 입장'), findsNothing);
      expect(fixture.state.status, AppSessionStatus.approvalPending);
    });
  }

  test('거절된 pending 회원은 가입 현황 화면으로 이동한다', () async {
    final fixture = createFixture();
    await fixture.state.register(
      name: '거절 전환 테스트',
      loginId: 'rejected-check@test.app',
      password: '123456',
    );
    final pending = await fixture.state.requestJoin(
      fixture.state.churches.first,
      onboarding: true,
    );
    await MockMembershipRepository(fixture.store)
        .reject(churchId: pending!.church.id, membershipId: pending.id);

    expect(
      await fixture.state.checkPendingMembershipApproval(),
      PendingMembershipCheckResult.rejected,
    );
    expect(fixture.state.status, AppSessionStatus.membershipStatus);
    expect(fixture.state.activeMembership, isNull);
    expect(fixture.home.homeLoadCount, 0);
  });

  test('approved 교회와 다른 교회의 pending 신청은 기존 Home 진입을 막지 않는다', () async {
    final fixture = createFixture();
    final user = fixture.store.userById('user-b')!;
    final pending = ChurchMembership(
      id: 'membership-b-pending',
      userId: user.id,
      church: fixture.store.churches.last,
      status: MembershipStatus.pending,
      requestedAt: DateTime(2026, 9, 23),
    );
    fixture.store.replaceUser(
      user.copyWith(memberships: [...user.memberships, pending]),
    );

    await fixture.state.signIn(
      loginId: 'member@church.app',
      password: 'test1234',
    );

    expect(fixture.state.status, AppSessionStatus.authenticated);
    expect(fixture.state.activeMembership?.church.id, 'sky-gate');
    expect(fixture.home.homeLoadCount, 1);
  });

  test('세션 복구 시 pending membership만 있으면 승인 대기 화면에 머문다', () async {
    final store = MockAppDataStore();
    const userId = 'restoring-pending-user';
    final pendingUser = AppUser(
      id: userId,
      name: '세션 복구 대기 회원',
      loginId: 'restore-pending@test.app',
      memberships: [
        ChurchMembership(
          id: 'restoring-pending-membership',
          userId: userId,
          church: store.churches.first,
          status: MembershipStatus.pending,
          requestedAt: DateTime(2026, 9, 23),
        ),
      ],
    );
    store.users.add(pendingUser);
    final home = CountingHomeRepository();
    final state = AppState(
      authRepository: RestoringMockAuthRepository(store, userId),
      churchRepository: MockChurchRepository(store),
      membershipRepository: MockMembershipRepository(store),
      roleRepository: MockRoleRepository(store),
      homeRepository: home,
      liveAccessService: MockLiveAccessService(),
      noticeRepository: MockNoticeRepository(),
    );

    await state.restoreSession();

    expect(state.status, AppSessionStatus.approvalPending);
    expect(state.activeMembership, isNull);
    expect(state.lastRequestedMembership?.id, 'restoring-pending-membership');
    expect(home.homeLoadCount, 0);
  });

  test('Case 2: pending 또는 approved 교회에는 중복 신청할 수 없다', () async {
    final fixture = createFixture();
    final auth = MockAuthRepository(fixture.store);
    final user = await auth.register(
      const RegisterRequest(
        name: '중복 테스트',
        loginId: 'duplicate@test.app',
        password: '123456',
      ),
    );
    final repository = MockMembershipRepository(fixture.store);
    await repository.requestJoin(userId: user.id, churchId: 'sky-gate');
    expect(
      () => repository.requestJoin(userId: user.id, churchId: 'sky-gate'),
      throwsA(isA<MembershipException>()),
    );
    final existing = fixture.store.userById('user-b')!;
    expect(
      () => repository.requestJoin(userId: existing.id, churchId: 'sky-gate'),
      throwsA(isA<MembershipException>()),
    );
  });

  test('Case 3: 성도 Role 승인 후 생방송, 영상, 공지 조회 권한이 적용된다', () async {
    final fixture = createFixture();
    final auth = MockAuthRepository(fixture.store);
    final repository = MockMembershipRepository(fixture.store);
    final user = await auth.register(
      const RegisterRequest(
        name: '승인 테스트',
        loginId: 'approve@test.app',
        password: '123456',
      ),
    );
    final pending = await repository.requestJoin(
      userId: user.id,
      churchId: 'sky-gate',
    );
    final approved = await repository.approve(
      churchId: pending.church.id,
      membershipId: pending.id,
      role: MockAppDataStore.memberRole,
    );
    expect(approved.status, MembershipStatus.approved);
    expect(approved.effectivePermissions, {
      AppPermission.liveAccess,
      AppPermission.vodView,
      AppPermission.mediaVideoView,
      AppPermission.mediaAudioView,
      AppPermission.noticeView,
    });
  });

  test('Case 4: 한 교회 거절은 계정 로그인과 다른 교회 Membership에 영향이 없다', () async {
    final fixture = createFixture();
    final auth = MockAuthRepository(fixture.store);
    final repository = MockMembershipRepository(fixture.store);
    final user = await auth.register(
      const RegisterRequest(
        name: '거절 테스트',
        loginId: 'reject@test.app',
        password: '123456',
      ),
    );
    final first = await repository.requestJoin(
      userId: user.id,
      churchId: 'sky-gate',
    );
    await repository.requestJoin(userId: user.id, churchId: 'bethel');
    await repository.reject(churchId: first.church.id, membershipId: first.id);
    final signedIn = await auth.signIn(
      loginId: 'reject@test.app',
      password: '123456',
    );
    expect(signedIn.memberships.first.status, MembershipStatus.rejected);
    expect(signedIn.memberships.last.status, MembershipStatus.pending);
  });

  test('Case 5: 복수 교회 전환 시 Role, Permission, 메뉴가 교회별로 격리된다', () async {
    final fixture = createFixture();
    await fixture.state.signIn(
      loginId: 'staff@church.app',
      password: 'test1234',
    );
    await fixture.state.activateChurch(
      fixture.state.currentUser!.approvedMemberships.first,
    );
    expect(
      NavigationPolicy.available(fixture.state.effectivePermissions)
          .map((item) => item.label),
      ['홈', '영상', '음성', '업무', '더보기'],
    );
    await fixture.state.activateChurch(
      fixture.state.currentUser!.approvedMemberships.last,
    );
    expect(fixture.state.activeMembership!.roleName, '성도');
    expect(
      NavigationPolicy.available(fixture.state.effectivePermissions)
          .map((item) => item.label),
      ['홈', '영상', '음성', '더보기'],
    );
  });

  test('activeChurch 변경 중 이전 교회의 홈 LIVE를 즉시 제거하고 새 교회 데이터를 로드한다', () async {
    final fixture = createFixture();
    await fixture.state.signIn(
      loginId: 'staff@church.app',
      password: 'test1234',
    );
    final memberships = fixture.state.currentUser!.approvedMemberships;
    await fixture.state.activateChurch(memberships.first);
    final firstChurchId = fixture.state.homeContent!.live!.churchId;

    final switching = fixture.state.activateChurch(memberships.last);
    expect(fixture.state.homeContent, isNull);
    await switching;

    expect(
      fixture.state.homeContent!.live!.churchId,
      memberships.last.church.id,
    );
    expect(fixture.state.homeContent!.live!.churchId, isNot(firstChurchId));
  });

  test('live.manage permission은 알려진 권한으로 안전하게 파싱된다', () {
    expect(AppPermission.fromCode('live.manage'), AppPermission.liveManage);
    expect(AppPermission.fromCode('future.permission'), isNull);
  });

  testWidgets('관리 메뉴는 schedule.manage와 live.manage 권한별로 노출된다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = createFixture();
    final user = fixture.store.userById('user-c')!;
    fixture.state
      ..currentUser = user
      ..activeMembership = user.approvedMemberships.first
      ..status = AppSessionStatus.authenticated;

    await tester.pumpWidget(
      AppScope(
        state: fixture.state,
        child: const MaterialApp(home: MoreScreen()),
      ),
    );
    expect(find.text('직원 관리자'), findsOneWidget);
    expect(find.text('하늘문교회'), findsAtLeastNWidgets(1));
    expect(find.text('교회 관리'), findsNothing);
    expect(find.text('예배 일정 관리'), findsNothing);
    expect(find.text('LIVE 방송 관리'), findsNothing);
    expect(find.text('팝업 공지 관리'), findsNothing);

    fixture.state.toggleRuntimePermission(AppPermission.scheduleManage);
    await tester.pump();
    expect(find.text('예배 관리'), findsOneWidget);
    expect(find.text('예배 일정 관리'), findsOneWidget);
    expect(find.text('LIVE 방송 관리'), findsNothing);

    fixture.state.toggleRuntimePermission(AppPermission.liveManage);
    await tester.pump();
    expect(find.text('LIVE 방송 관리'), findsOneWidget);

    fixture.state.toggleRuntimePermission(AppPermission.popupNoticeManage);
    await tester.pump();
    expect(find.text('팝업 공지 관리'), findsOneWidget);

    fixture.state.toggleRuntimePermission(AppPermission.popupNoticeManage);
    await tester.pump();
    expect(find.text('팝업 공지 관리'), findsNothing);

    fixture.state.toggleRuntimePermission(AppPermission.scheduleManage);
    await tester.pump();
    expect(find.text('예배 일정 관리'), findsNothing);
    expect(find.text('LIVE 방송 관리'), findsOneWidget);

    fixture.state.toggleRuntimePermission(AppPermission.liveManage);
    await tester.pump();
    expect(find.text('LIVE 방송 관리'), findsNothing);
    expect(find.text('교회 관리'), findsNothing);
  });

  testWidgets('공지 열람 권한이 있어도 더보기 일반 메뉴는 계정 관리만 표시한다', (tester) async {
    final fixture = createFixture();
    final user = fixture.store.userById('user-c')!;
    final membershipWithoutNoticeView = user.approvedMemberships.last.copyWith(
      excludedPermissions: {AppPermission.noticeView},
    );
    expect(
      membershipWithoutNoticeView.effectivePermissions.contains(
        AppPermission.noticeView,
      ),
      isFalse,
    );
    fixture.state
      ..currentUser = user
      ..activeMembership = membershipWithoutNoticeView
      ..status = AppSessionStatus.authenticated;

    await tester.pumpWidget(
      AppScope(
        state: fixture.state,
        child: const MaterialApp(home: MoreScreen()),
      ),
    );
    expect(find.text('공지사항'), findsNothing);

    fixture.state.toggleRuntimePermission(AppPermission.noticeView);
    await tester.pump();
    expect(find.text('공지사항'), findsNothing);
  });

  testWidgets('live.access만으로는 교회 관리나 LIVE 관리 메뉴가 노출되지 않는다', (tester) async {
    final fixture = createFixture();
    final user = fixture.store.userById('user-c')!;
    final memberMembership = user.approvedMemberships.last;
    fixture.state
      ..currentUser = user
      ..activeMembership = memberMembership
      ..status = AppSessionStatus.authenticated;

    await tester.pumpWidget(
      AppScope(
        state: fixture.state,
        child: const MaterialApp(home: MoreScreen()),
      ),
    );

    expect(fixture.state.has(AppPermission.liveAccess), isTrue);
    expect(fixture.state.has(AppPermission.liveManage), isFalse);
    expect(find.text('LIVE 방송 관리'), findsNothing);
    expect(find.text('교회 관리'), findsNothing);
  });

  for (final expired in [false, true]) {
    final action = expired ? '세션 만료' : '로그아웃';
    testWidgets('더보기에서 연 교회 가입 현황에서 $action 후 로그인 화면만 남는다', (tester) async {
      final fixture = createFixture();
      final user = fixture.store.userById('user-b')!;
      fixture.state
        ..currentUser = user
        ..activeMembership = user.approvedMemberships.single
        ..status = AppSessionStatus.authenticated;
      await tester.pumpWidget(ChurchApp(appState: fixture.state));
      await tester.tap(find.text('더보기').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('교회 가입 현황'));
      await tester.pumpAndSettle();
      expect(find.text('내 소속 교회'), findsOneWidget);
      if (expired) {
        await fixture.state.handleSessionExpired();
      } else {
        await tester.tap(find.text('로그아웃'));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('내 소속 교회'), findsNothing);
      expect(find.text('로그인'), findsOneWidget);
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
        isFalse,
      );
    });
  }

  testWidgets('더보기에서 교회 변경을 숨기고 로그아웃을 유지한다', (tester) async {
    final fixture = createFixture();
    final user = fixture.store.userById('user-c')!;
    fixture.state
      ..currentUser = user
      ..activeMembership = user.approvedMemberships.first
      ..status = AppSessionStatus.authenticated;

    await tester.pumpWidget(
      AppScope(
        state: fixture.state,
        child: MaterialApp(
          home: AnimatedBuilder(
            animation: fixture.state,
            builder: (context, _) =>
                fixture.state.status == AppSessionStatus.signedOut
                ? const Scaffold(body: Center(child: Text('signed out')))
                : const MoreScreen(),
          ),
        ),
      ),
    );
    expect(find.text('교회 변경'),findsNothing);
    expect(find.text('비밀번호 변경'),findsNothing);
    await tester.ensureVisible(find.text('로그아웃'));
    await tester.tap(find.text('로그아웃'));
    await tester.pump();
    expect(fixture.state.status, AppSessionStatus.signedOut);
    expect(find.text('signed out'), findsOneWidget);
  });

  testWidgets('더보기는 일반 viewport에서 본문을 스크롤하지 않는다', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = createFixture();
    final user = fixture.store.userById('user-b')!;
    fixture.state
      ..currentUser = user
      ..activeMembership = user.approvedMemberships.single
      ..status = AppSessionStatus.authenticated;

    await tester.pumpWidget(
      AppScope(
        state: fixture.state,
        child: const MaterialApp(home: MoreScreen()),
      ),
    );

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.maxScrollExtent, 0);
    await tester.drag(find.byType(Scrollable), const Offset(0, -120));
    await tester.pump();
    expect(scrollable.position.pixels, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('더보기는 작은 viewport에서 본문을 스크롤한다', (tester) async {
    tester.view.physicalSize = const Size(320, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = createFixture();
    final user = fixture.store.userById('user-b')!;
    fixture.state
      ..currentUser = user
      ..activeMembership = user.approvedMemberships.single
      ..status = AppSessionStatus.authenticated;

    await tester.pumpWidget(
      AppScope(
        state: fixture.state,
        child: const MaterialApp(home: MoreScreen()),
      ),
    );

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    await tester.drag(find.byType(Scrollable), const Offset(0, -120));
    await tester.pump();
    expect(scrollable.position.pixels, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  test('Case 6: Role Permission에 추가와 제외를 반영한다', () async {
    final fixture = createFixture();
    final auth = MockAuthRepository(fixture.store);
    final repository = MockMembershipRepository(fixture.store);
    final user = await auth.register(
      const RegisterRequest(
        name: '권한 테스트',
        loginId: 'override@test.app',
        password: '123456',
      ),
    );
    final pending = await repository.requestJoin(
      userId: user.id,
      churchId: 'sky-gate',
    );
    final approved = await repository.approve(
      churchId: pending.church.id,
      membershipId: pending.id,
      role: MockAppDataStore.memberRole,
      addedPermissions: {AppPermission.mediaAudioView},
      excludedPermissions: {AppPermission.vodView, AppPermission.mediaVideoView},
    );
    expect(approved.effectivePermissions, {
      AppPermission.liveAccess,
      AppPermission.mediaAudioView,
      AppPermission.noticeView,
    });
    expect(
      NavigationPolicy.available(approved.effectivePermissions)
          .map((item) => item.label),
      ['홈', '음성', '더보기'],
    );
  });

  testWidgets('다른 교회 승인 권한은 대기 중인 교회의 공통 비밀번호를 대신하지 않는다', (tester) async {
    final fixture = createFixture();
    await tester.runAsync(
      () => fixture.state.signIn(
        loginId: 'member@church.app',
        password: 'test1234',
      ),
    );
    final active = fixture.state.activeMembership!;
    final church = fixture.state.joinableChurches.first;
    await fixture.state.requestJoin(church, onboarding: false);
    await fixture.state.liveAccessService.setPassword(church.id, '012345');
    await tester.pumpWidget(ChurchApp(appState: fixture.state));
    await tester.tap(find.text('더보기').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('교회 가입 현황'));
    await tester.pumpAndSettle();
    final button = find.text('${church.name} 생방송 입장');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('방송 입장'), findsOneWidget);
    expect(fixture.state.activeMembership?.id, active.id);
  });

  test('Case 7: pending Membership은 권한 없이 LIVE 비밀번호로 입장한다', () async {
    final fixture = createFixture();
    await fixture.state.register(
      name: '대기 테스트',
      loginId: 'pending@test.app',
      password: '123456',
    );
    final pending = await fixture.state.requestJoin(
      fixture.state.churches.first,
      onboarding: true,
    );
    expect(pending!.effectivePermissions, isEmpty);
    expect(fixture.state.has(AppPermission.liveAccess), isFalse);
    await fixture.state.liveAccessService.setPassword(
      pending.church.id,
      '123456',
    );
    final grant = await fixture.state.liveAccessService.verifyPassword(
      churchId: pending.church.id,
      liveId: 'pending-live',
      password: '123456',
    );
    expect(grant?.liveId, 'pending-live');
  });

  test('Case 8: 기존 User A/B/C 내비게이션 정책이 유지된다', () async {
    final fixture = createFixture();
    await fixture.state.signIn(loginId: 'new@church.app', password: 'test1234');
    await fixture.state.activateChurch(
      fixture.state.currentUser!.approvedMemberships.first,
    );
    expect(
      NavigationPolicy.available(fixture.state.effectivePermissions)
          .map((item) => item.label),
      ['홈', '더보기'],
    );
    await fixture.state.signOut();
    await fixture.state.signIn(
      loginId: 'member@church.app',
      password: 'test1234',
    );
    expect(
      NavigationPolicy.available(fixture.state.effectivePermissions)
          .map((item) => item.label),
      ['홈', '영상', '음성', '더보기'],
    );
    await fixture.state.signOut();
    await fixture.state.signIn(
      loginId: 'staff@church.app',
      password: 'test1234',
    );
    await fixture.state.activateChurch(
      fixture.state.currentUser!.approvedMemberships.first,
    );
    expect(
      NavigationPolicy.available(fixture.state.effectivePermissions)
          .map((item) => item.label),
      ['홈', '영상', '음성', '업무', '더보기'],
    );
  });

  test('Effective Permission 공식과 중복 이메일 검증을 유지한다', () async {
    expect(
      EffectivePermission.calculate(
        rolePermissions: {AppPermission.liveAccess, AppPermission.vodView},
        addedPermissions: {AppPermission.mediaAudioView},
        excludedPermissions: {AppPermission.vodView},
      ),
      {AppPermission.liveAccess, AppPermission.mediaAudioView},
    );
    final store = MockAppDataStore();
    final auth = MockAuthRepository(store);
    expect(
      () => auth.register(
        const RegisterRequest(
          name: '중복',
          loginId: 'member@church.app',
          password: '123456',
        ),
      ),
      throwsA(isA<AuthException>()),
    );
  });
}
