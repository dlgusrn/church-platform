import 'package:church_app/core/theme/app_theme.dart';
import 'package:church_app/app/app_scope.dart';
import 'package:church_app/app/app_state.dart';
import 'package:church_app/core/auth/mock_auth_repository.dart';
import 'package:church_app/core/mock/mock_app_data_store.dart';
import 'package:church_app/core/permission/app_permission.dart';
import 'package:church_app/core/permission/mock_role_repository.dart';
import 'package:church_app/features/church/data/mock_church_repository.dart';
import 'package:church_app/features/church/data/mock_membership_repository.dart';
import 'package:church_app/features/home/data/home_repository.dart';
import 'package:church_app/features/home/domain/home_models.dart';
import 'package:church_app/features/home/presentation/live_broadcast_admin_screen.dart';
import 'package:church_app/features/home/presentation/worship_schedule_admin_screen.dart';
import 'package:church_app/features/live/data/mock_live_access_service.dart';
import 'package:church_app/features/notices/data/mock_notice_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('예배 일정 저장 refresh는 Future를 반환하지 않고 한 번만 조회한다', (tester) async {
    final repository = RecordingHomeRepository();
    final state = createAdminState(repository);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: WorshipScheduleAdminScreen()),
      ),
    );
    await tester.pump();
    expect(repository.scheduleFetches, 1);

    state.toggleRuntimePermission(AppPermission.vodView);
    await tester.pump();
    expect(repository.scheduleFetches, 1);

    await tester.tap(find.byTooltip('예배 일정 등록'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '테스트 예배');
    await tester.enterText(fields.at(1), '주일 오전');
    await tester.ensureVisible(find.text('저장'));
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(repository.scheduleCreates, 1);
    expect(repository.scheduleFetches, 2);
  });

  testWidgets('LIVE 저장 refresh는 Future를 반환하지 않고 한 번만 조회한다', (tester) async {
    final repository = RecordingHomeRepository();
    final state = createAdminState(repository);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: LiveBroadcastAdminScreen()),
      ),
    );
    await tester.pump();
    expect(repository.liveFetches, 1);

    state.toggleRuntimePermission(AppPermission.vodView);
    await tester.pump();
    expect(repository.liveFetches, 1);

    await tester.tap(find.byTooltip('LIVE 방송 등록'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '특별 방송');
    await tester.enterText(fields.at(1), 'https://youtu.be/test-live');
    await tester.ensureVisible(find.text('저장'));
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(repository.liveCreates, 1);
    expect(repository.liveFetches, 2);
  });

  testWidgets('예배 일정 관리는 active와 inactive 항목을 Backend 순서대로 표시한다', (
    tester,
  ) async {
    final repository = RecordingHomeRepository()
      ..schedules.addAll([
        _schedule('second', '둘째 예배', false),
        _schedule('first', '첫째 예배', true),
      ]);
    final state = createAdminState(repository);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: WorshipScheduleAdminScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('활성'), findsOneWidget);
    expect(find.text('비활성'), findsOneWidget);
    expect(find.text('둘째 예배'), findsOneWidget);
    expect(find.text('첫째 예배'), findsOneWidget);
    expect(find.byTooltip('예배 일정 등록'), findsOneWidget);
    await tester.tap(find.text('둘째 예배'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('예배 일정 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(repository.schedules.length, 2);
    await tester.tap(find.byTooltip('예배 일정 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(repository.schedules.single.title, '첫째 예배');
    expect(find.text('둘째 예배'), findsNothing);

  });

  testWidgets('목록에서 예정 방송 시작, 종료, 재시작을 바로 처리한다', (tester) async {
    final repository = RecordingHomeRepository()
      ..broadcasts.add(_broadcast('first', LiveBroadcastStatus.scheduled));
    final state = createAdminState(repository);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(theme: AppTheme.light, home: const LiveBroadcastAdminScreen()),
      ),
    );
    await tester.pumpAndSettle();
    for (final step in [
      ('방송 시작', '방송 중'),
      ('방송 종료', '종료'),
      ('다시 시작', '방송 중'),
    ]) {
      await tester.tap(find.text(step.$1));
      await tester.pumpAndSettle();
      expect(find.text(step.$2), findsOneWidget);
      expect(find.byType(LiveBroadcastEditorScreen), findsNothing);
    }
  });

  testWidgets('LIVE 관리 목록은 모든 status를 text label로 표시한다', (tester) async {
    final repository = RecordingHomeRepository()
      ..broadcasts.addAll([
        _broadcast('scheduled', LiveBroadcastStatus.scheduled),
        _broadcast('live', LiveBroadcastStatus.live),
        _broadcast('ended', LiveBroadcastStatus.ended),
      ]);
    final state = createAdminState(repository);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: LiveBroadcastAdminScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('예정'), findsOneWidget);
    expect(find.text('방송 중'), findsOneWidget);
    expect(find.text('종료'), findsOneWidget);
    expect(find.text('기본 비밀번호'), findsOneWidget);
    expect(find.text('https://youtu.be/test-live'), findsNothing);
    expect(find.byTooltip('LIVE 방송 등록'), findsOneWidget);
  });

  testWidgets('방송이 없어도 교회 기본 비밀번호를 설정하고 변경·해제한다', (tester) async {
    final state = createAdminState(RecordingHomeRepository());
    final id = state.activeMembership!.church.id;
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: LiveBroadcastAdminScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('기본 비밀번호'));
    await tester.pumpAndSettle();
    expect(find.text('현재 상태 · 미설정'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '12');
    await tester.tap(find.text('저장'));
    await tester.pump();
    expect(find.text('숫자 6자리를 입력해주세요.'), findsOneWidget);
    for (final password in ['012345', '654321']) {
      await tester.enterText(find.byType(TextField), password);
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(find.text('현재 상태 · 설정됨'), findsOneWidget);
      expect(await state.liveAccessService.hasPassword(id), isTrue);
      expect(await state.liveAccessService.hasPassword('other'), isFalse);
    }
    await tester.tap(find.text('기본 비밀번호 해제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('해제'));
    await tester.pumpAndSettle();
    expect(await state.liveAccessService.hasPassword(id), isFalse);
  });

  testWidgets('LIVE custom type에서만 사용자 지정 예배명 input을 표시한다', (tester) async {
    final state = createAdminState(RecordingHomeRepository());
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: LiveBroadcastAdminScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('LIVE 방송 등록'));
    await tester.pumpAndSettle();

    expect(find.text('사용자 지정 예배명'), findsNothing);
    await tester.tap(find.text('특별성회'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('직접 입력').last);
    await tester.pumpAndSettle();
    expect(find.text('사용자 지정 예배명'), findsOneWidget);
  });

  testWidgets('live.access만으로 LIVE 관리 action은 보이지 않는다', (tester) async {
    final repository = RecordingHomeRepository();
    final state = createAdminState(repository)
      ..toggleRuntimePermission(AppPermission.liveManage);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: LiveBroadcastAdminScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(state.has(AppPermission.liveAccess), isTrue);
    expect(find.byTooltip('LIVE 방송 등록'), findsNothing);
    expect(find.text('LIVE 방송을 관리할 권한이 없습니다.'), findsOneWidget);
  });
}

WorshipSchedule _schedule(String id, String title, bool active) =>
    WorshipSchedule(
      id: id,
      churchId: 'sky-gate',
      title: title,
      dayLabel: '주일',
      time: '11:00:00',
      displayOrder: active ? 1 : 2,
      isActive: active,
    );

LiveBroadcast _broadcast(String id, LiveBroadcastStatus status) =>
    LiveBroadcast(
      id: id,
      churchId: 'sky-gate',
      broadcastDate: DateTime(2026, 9, 6),
      worshipType: LiveWorshipType.special,
      displayTitle: '$id 방송',
      youtubeUrl: 'https://youtu.be/test-live',
      status: status,
    );

AppState createAdminState(HomeRepository homeRepository) {
  final store = MockAppDataStore();
  final state = AppState(
    authRepository: MockAuthRepository(store),
    churchRepository: MockChurchRepository(store),
    membershipRepository: MockMembershipRepository(store),
    roleRepository: MockRoleRepository(store),
    homeRepository: homeRepository,
    liveAccessService: MockLiveAccessService(),
    noticeRepository: MockNoticeRepository(),
  );
  final user = store.userById('user-c')!;
  state
    ..currentUser = user
    ..activeMembership = user.approvedMemberships.first
    ..status = AppSessionStatus.authenticated
    ..toggleRuntimePermission(AppPermission.scheduleManage)
    ..toggleRuntimePermission(AppPermission.liveManage);
  return state;
}

class RecordingHomeRepository implements HomeRepository {
  int scheduleFetches = 0;
  int scheduleCreates = 0;
  int liveFetches = 0;
  int liveCreates = 0;
  final List<WorshipSchedule> schedules = [];
  final List<LiveBroadcast> broadcasts = [];

  @override
  Future<HomeContent> getHomeContent(
    String churchId, {
    bool includeSchedules = true,
  }) async => HomeContent(
    live: null,
    schedules: includeSchedules ? List.unmodifiable(schedules) : const [],
    recentVideos: const [],
  );

  @override
  Future<List<WorshipSchedule>> getWorshipSchedules(
    String churchId, {
    bool includeInactive = false,
  }) async {
    scheduleFetches++;
    return List.unmodifiable(schedules);
  }

  @override
  Future<WorshipSchedule> createWorshipSchedule(
    String churchId,
    WorshipScheduleDraft draft,
  ) async {
    scheduleCreates++;
    final schedule = WorshipSchedule(
      id: 'schedule-$scheduleCreates',
      churchId: churchId,
      title: draft.title,
      dayLabel: draft.dayLabel,
      time: draft.time,
      displayOrder: draft.displayOrder,
      isActive: draft.isActive,
    );
    schedules.add(schedule);
    return schedule;
  }

  @override
  Future<WorshipSchedule> updateWorshipSchedule(
    String churchId,
    String scheduleId,
    WorshipScheduleDraft draft,
  ) => throw UnimplementedError();

  @override
  Future<void> deleteWorshipSchedule(String churchId, String scheduleId) async {
    schedules.removeWhere((item) => item.id == scheduleId);
  }

  @override
  Future<List<LiveBroadcast>> getLiveBroadcasts(String churchId) async {
    liveFetches++;
    return List.unmodifiable(broadcasts);
  }

  @override
  Future<LiveBroadcast> createLiveBroadcast(
    String churchId,
    LiveBroadcastDraft draft,
  ) async {
    liveCreates++;
    final broadcast = LiveBroadcast(
      id: 'live-$liveCreates',
      churchId: churchId,
      broadcastDate: draft.broadcastDate,
      worshipType: draft.worshipType,
      customWorshipName: draft.customWorshipName,
      titleOverride: draft.titleOverride,
      displayTitle: draft.titleOverride ?? '특별 방송',
      youtubeUrl: draft.youtubeUrl,
      status: draft.status,
    );
    broadcasts.add(broadcast);
    return broadcast;
  }

  @override
  Future<LiveBroadcast> setLiveStatus(
    String churchId,
    String broadcastId,
    LiveBroadcastStatus status,
  ) async {
    final index = broadcasts.indexWhere((b) => b.id == broadcastId);
    return broadcasts[index] = _broadcast(broadcastId, status);
  }

  @override
  Future<LiveBroadcast> updateLiveBroadcast(
    String churchId,
    String broadcastId,
    LiveBroadcastDraft draft,
  ) => throw UnimplementedError();
}
