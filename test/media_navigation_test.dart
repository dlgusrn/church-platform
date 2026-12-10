import 'package:church_app/app/app_scope.dart';
import 'package:church_app/app/app_state.dart';
import 'package:church_app/app/main_shell.dart';
import 'package:church_app/core/auth/mock_auth_repository.dart';
import 'package:church_app/core/mock/mock_app_data_store.dart';
import 'package:church_app/core/network/api_client.dart';
import 'package:church_app/core/permission/app_permission.dart';
import 'package:church_app/core/permission/mock_role_repository.dart';
import 'package:church_app/features/audio/audio_repository.dart';
import 'package:church_app/features/church/data/mock_church_repository.dart';
import 'package:church_app/features/church/data/mock_membership_repository.dart';
import 'package:church_app/features/home/data/mock_home_repository.dart';
import 'package:church_app/features/live/data/mock_live_access_service.dart';
import 'package:church_app/features/notices/data/mock_notice_repository.dart';
import 'package:church_app/features/video/data/api_video_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Client extends Fake implements ApiClient {
  int scans = 0;
  String? played;

  @override
  Future<dynamic> get(String path) async {
    if (path.endsWith('/nas/video/recent')) {
      if (scans++ == 0) return {'pending': true, 'items': []};
      return {
        'pending': false,
        'items': [
          {
            'id': 'nas/설교/261208밤.mp4',
            'church_id': path.split('/')[4],
            'title': '밤',
            'source_type': 'synology',
            'nas_path': '설교/261208밤.mp4',
            'recorded_at': '2026-12-08',
          },
        ],
      };
    }
    if (path.contains('folder-counts')) return {'counts': {}};
    if (!path.contains('/nas/'))
      return path.contains('/audio') ? [] : {'items': [], 'total': 0};
    final folder = Uri.parse(path).queryParameters['folder']!;
    final name = folder.isEmpty
        ? '2017년'
        : folder == '2017년'
        ? '12월'
        : path.contains('/audio/')
        ? '설교.mp3'
        : '설교.mp4';
    return {
      'items': [
        {
          'name': name,
          'folder': !name.contains('.'),
          'path': folder.isEmpty ? name : '$folder/$name',
        },
      ],
    };
  }

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body}) async {
    played = body?['path'] as String?;
    throw StateError('offline');
  }
}

AppState makeState(_Client client) {
  final store = MockAppDataStore();
  final user = store.userById('user-a')!;

  final state =
      AppState(
          authRepository: MockAuthRepository(store),
          churchRepository: MockChurchRepository(store),
          membershipRepository: MockMembershipRepository(store),
          roleRepository: MockRoleRepository(store),
          homeRepository: MockHomeRepository(),
          liveAccessService: MockLiveAccessService(),
          noticeRepository: MockNoticeRepository(),
          videoRepository: ApiVideoRepository(client),
          audioRepository: AudioRepository(client),
        )
        ..currentUser = user
        ..activeMembership = user.approvedMemberships.first.copyWith(
          resolvedPermissions: {
            AppPermission.mediaVideoView,
            AppPermission.mediaAudioView,
          },
        )
        ..status = AppSessionStatus.authenticated;
  return state;
}

void main() {
  testWidgets('홈은 NAS 집계 후 날짜를 표시하고 같은 경로로 재생 요청한다', (t) async {
    final client = _Client();
    final state = makeState(client);
    await state.refreshVideos();
    expect(state.home.videosPending, isTrue);
    await t.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: MainShell()),
      ),
    );
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    expect(state.home.videosPending, isFalse);
    final title = find.text('261208밤.mp4');
    await t.scrollUntilVisible(
      title,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('261208밤'), findsOneWidget);
    await t.tap(title);
    await t.pumpAndSettle();
    expect(client.played, '설교/261208밤.mp4');
    expect(find.byType(NavigationBar), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('영상과 음성의 하위 폴더, 재생 화면에서 하단 메뉴로 이동한다', (t) async {
    final client = _Client();
    final state = makeState(client);
    await t.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: MainShell()),
      ),
    );
    final bar = find.byType(NavigationBar);
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
      expect(bar, findsOneWidget);
    }

    Finder tab(String name) =>
        find.descendant(of: bar, matching: find.text(name));
    for (final name in ['영상', '음성']) {
      await tap(tab(name));
      expect(t.widget<NavigationBar>(bar).selectedIndex, name == '영상' ? 1 : 2);
      expect(find.byTooltip('공개 목록'), findsNothing);
      expect(find.byTooltip('전체 검색'), findsOneWidget);
      await tap(tab(name));
      await tap(find.text('2017년'));
      await tap(find.text('12월'));
      await tap(find.text(name == '영상' ? '설교.mp4' : '설교.mp3'));
      expect(find.textContaining('다시 시도'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('12월'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('2017년'), findsOneWidget);
      await tap(find.text('12월'));
      await tap(find.text(name == '영상' ? '설교.mp4' : '설교.mp3'));
    }
    await tap(tab('영상'));
    expect(find.text('2017년'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    state.dispose();
  });
}
