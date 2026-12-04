import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../shared/models/user.dart';
import '../data/live_access_service.dart';
import '../../home/domain/home_models.dart';
import 'live_password_screen.dart';
import 'live_player_screen.dart';

abstract final class LiveEntry {
  static Future<void> openCurrent(BuildContext context, String churchId) async {
    final state = AppScope.of(context);
    try {
      final content = await state.homeRepository.getHomeContent(
        churchId,
        includeSchedules: false,
      );
      if (!context.mounted) return;
      final live = content.live;
      if (live == null || live.churchId != churchId || !live.isLive) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('현재 진행 중인 생방송이 없습니다.')));
        return;
      }
      await open(context, live);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('생방송을 확인하지 못했습니다. 다시 시도해주세요.')),
        );
      }
    }
  }

  static Future<void> open(BuildContext context, LiveBroadcast live) async {
    final state = AppScope.of(context);
    final membership = state.currentUser?.memberships
        .where((item) => item.church.id == live.churchId)
        .firstOrNull;
    if (!live.isLive ||
        membership == null ||
        membership.status == MembershipStatus.rejected)
      return;
    if (live.viewerApproved ?? membership.isApproved) {
      if (live.youtubeUrl.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('방송 정보를 새로고침한 뒤 다시 입장해주세요.')),
        );
        return;
      }
      await LivePlayerScreen.open(
        context,
        live: live,
        grant: LiveAccessGrant(liveId: live.id, grantedAt: DateTime.now()),
      );
      return;
    }
    if (!live.hasEntryPassword) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('교회 공통 방송 비밀번호가 설정되지 않았습니다. 관리자에게 문의해주세요.'),
        ),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LivePasswordScreen(
          live: live,
          accessService: state.liveAccessService,
        ),
      ),
    );
  }
}
