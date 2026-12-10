import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_app/app/app_scope.dart';
import 'package:church_app/app/app_state.dart';
import 'package:church_app/app/main_shell.dart';
import 'package:church_app/core/auth/mock_auth_repository.dart';
import 'package:church_app/core/mock/mock_app_data_store.dart';
import 'package:church_app/core/permission/mock_role_repository.dart';
import 'package:church_app/core/theme/app_theme.dart';
import 'package:church_app/features/church/data/mock_church_repository.dart';
import 'package:church_app/features/church/data/mock_membership_repository.dart';
import 'package:church_app/features/home/data/mock_home_repository.dart';
import 'package:church_app/features/home/domain/home_models.dart';
import 'package:church_app/features/home/presentation/live_broadcast_admin_screen.dart';
import 'package:church_app/features/live/presentation/live_password_screen.dart';
import 'package:church_app/features/notices/data/mock_notice_repository.dart';
import 'package:church_app/features/notices/domain/notice_models.dart';
import 'package:church_app/features/notices/presentation/notices_screen.dart';
import 'package:church_app/features/popup_notices/domain/popup_notice_models.dart';

void main() {
  testWidgets('방송 및 공지 시연 화면 저장', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final out = Directory('build/demo')..createSync(recursive: true);
    await tester.runAsync(() async {
      final font = File(
        Platform.environment['DEMO_FONT'] ??
            '/System/Library/Fonts/Supplemental/AppleGothic.ttf',
      ).readAsBytesSync();
      for (final family in [
        'Roboto',
        'Apple SD Gothic Neo',
        'Arial',
        '.SF Pro Text',
        '.SF Pro Display',
      ]) {
        await (FontLoader(
          family,
        )..addFont(Future.value(ByteData.sublistView(font)))).load();
      }
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    final store = MockAppDataStore();
    final home = MockHomeRepository();
    final notices = MockNoticeRepository();
    final user = store.userById('user-b')!;
    final member = user.approvedMemberships.single;
    final id = member.church.id;
    final state =
        AppState(
            authRepository: MockAuthRepository(store),
            churchRepository: MockChurchRepository(store),
            membershipRepository: MockMembershipRepository(store),
            roleRepository: MockRoleRepository(store),
            homeRepository: home,
            liveAccessService: home.liveAccess,
            noticeRepository: notices,
          )
          ..currentUser = user
          ..activeMembership = member
          ..status = AppSessionStatus.authenticated;
    final now = DateTime.now();
    await home.liveAccess.setPassword(id, '123456');
    final live = await home.updateLiveBroadcast(
      id,
      'live-$id',
      LiveBroadcastDraft(
        broadcastDate: now,
        youtubeUrl: 'https://youtu.be/demo',
        status: LiveBroadcastStatus.live,
        worshipType: LiveWorshipType.day,
        titleOverride: '주일 대예배',
      ),
    );
    await home.createLiveBroadcast(
      id,
      LiveBroadcastDraft(
        broadcastDate: now,
        youtubeUrl: 'https://youtu.be/evening',
        status: LiveBroadcastStatus.scheduled,
        worshipType: LiveWorshipType.night,
        titleOverride: '주일 저녁예배',
      ),
    );
    await notices.createNotice(
      id,
      const NoticeDraft(
        title: '주일학교 성탄 발표회 안내',
        content: '성탄 발표회는 주일 저녁예배 후 본당에서 진행됩니다.\n\n참여하는 어린이와 교사는 오후 5시까지 교육관으로 모여 주세요.',
        isPinned: true,
      ),
    );
    await notices.createNotice(
      id,
      const NoticeDraft(
        title: '12월 봉사 일정 안내',
        content: '더보기에서 이번 달 일정을 확인해 주세요.',
        isPinned: false,
      ),
    );
    state.homeNotices = await notices.listNotices(id);
    void showHome(bool on) {
      state.homeContent = HomeContent(
        live: on ? live : null,
        recentVideos: const [],
        schedules: [
          for (final (name, time) in [
            ('대예배', '10:20:00'),
            ('저녁예배', '19:00:00'),
          ])
            WorshipSchedule(
              id: name,
              churchId: id,
              title: name,
              dayLabel: '주일',
              time: time,
              displayOrder: 0,
              isActive: true,
            ),
        ],
      );
    }

    final key = GlobalKey();
    Future<void> screen(Widget child) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: AppScope(
            state: state,
            child: MaterialApp(
              key: UniqueKey(),
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light,
              home: child,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      expect(tester.takeException(), isNull);
      final box =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await box.toImage(pixelRatio: 2);
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        File('${out.path}/$name.png')
            .writeAsBytesSync(bytes.buffer.asUint8List());
        image.dispose();
      });
    }

    state.activeMembership = member.copyWith(role: MockAppDataStore.adminRole);
    await screen(const LiveBroadcastAdminScreen());
    await capture('admin');
    state.activeMembership = member;
    showHome(true);
    await screen(const MainShell());
    await capture('live');
    await screen(
      LivePasswordScreen(live: live, accessService: home.liveAccess),
    );
    await capture('password');
    showHome(false);
    await screen(const MainShell());
    await capture('ended');
    await screen(const NoticesScreen());
    await capture('list');
    await tester.tap(find.text('주일학교 성탄 발표회 안내'));
    await tester.pumpAndSettle();
    await capture('detail');
    state.pendingPopupNotice = PopupNotice(
      id: 'sample',
      churchId: id,
      authorMembershipId: 'demo',
      title: '주일예배 장소 안내',
      content: '이번 주 주일 대예배는 교육관 2층에서 드립니다. 예배 시간은 오전 10시 20분으로 동일합니다.',
      startsAt: now,
      endsAt: now.add(const Duration(hours: 1)),
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );
    await screen(const MainShell());
    await capture('popup');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
