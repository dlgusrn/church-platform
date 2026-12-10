
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/auth/api_auth_repository.dart';
import '../../notifications/notifications.dart';
import '../../../core/network/api_config.dart';
import '../../../core/auth/auth_repository.dart';
import '../../auth/presentation/account_screen.dart';
import '../../auth/presentation/password_reset_screen.dart';
import '../../../core/permission/app_permission.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/overflow_only_scroll_physics.dart';
import '../../church/presentation/admin_tools.dart';
import '../../church/presentation/membership_admin_screen.dart';
import '../../church/presentation/role_admin_screen.dart';
import '../../church/presentation/membership_status_screen.dart';
import '../../church/presentation/membership_status_view.dart';
import '../../home/presentation/live_broadcast_admin_screen.dart';
import '../../home/presentation/worship_schedule_admin_screen.dart';
import '../../popup_notices/presentation/popup_notice_admin_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final membership = state.currentChurchMembership!;
    final account = state.authRepository;
    final user = state.currentUser!;
    final permissions = state.effectivePermissions.toList()
      ..sort((a, b) => a.code.compareTo(b.code));
    void open(Widget screen) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen));
    Widget item(String title, IconData icon, Widget Function() screen) =>
        _MoreMenuItem(title: title, icon: icon, onTap: () => open(screen()));
    final church = <Widget>[
      if (user.isPlatformAdmin && account is PasswordResetRepository)
        item(
          '회원 비밀번호 초기화',
          Icons.lock_reset_rounded,
          () => PasswordResetScreen(
            repository: account as PasswordResetRepository,
            issue: true,
          ),
        ),
      if (state.has(AppPermission.memberView))
        item(
          '가입 승인 관리',
          Icons.people_outline_rounded,
          () => const MembershipAdminScreen(),
        ),
      if (account is ApiAuthRepository &&
          state.has(AppPermission.memberView) &&
          state.has(AppPermission.roleView) &&
          state.has(AppPermission.permissionManage))
        item(
          '관리자 등록',
          Icons.person_add_outlined,
          () => AdminToolScreen(
            client: account.client,
            churchId: membership.church.id,
            churchName: membership.church.name,
            allowed: permissions.toSet(),
            history: false,
          ),
        ),
      if (state.has(AppPermission.roleView))
        item(
          '역할 및 권한 관리',
          Icons.admin_panel_settings_outlined,
          () => RoleAdminScreen(
            repository: state.roleRepository,
            churchId: membership.church.id,
            churchName: membership.church.name,
            ownRoleId: membership.role?.id,
            allowed: state.effectivePermissions,
          ),
        ),
      if (state.has(AppPermission.popupNoticeManage))
        item(
          '팝업 공지 관리',
          Icons.campaign_outlined,
          () => const PopupNoticeAdminScreen(),
        ),
      if (account is ApiAuthRepository && state.has(AppPermission.churchManage))
        item(
          '이력',
          Icons.history,
          () => AdminToolScreen(
            client: account.client,
            churchId: membership.church.id,
            churchName: membership.church.name,
            allowed: permissions.toSet(),
            history: true,
          ),
        ),
    ];
    final worship = <Widget>[
      if (state.has(AppPermission.scheduleManage))
        item(
          '예배 일정 관리',
          Icons.event_note_outlined,
          () => const WorshipScheduleAdminScreen(),
        ),
      if (state.has(AppPermission.liveManage))
        item(
          'LIVE 방송 관리',
          Icons.live_tv_outlined,
          () => const LiveBroadcastAdminScreen(),
        ),
    ];
    final hasDeveloperTools = state.hasAny({
      AppPermission.memberView,
      AppPermission.memberManage,
      AppPermission.roleView,
      AppPermission.permissionManage,
    });

    return Scaffold(
      appBar: AppBar(title: const Text('더보기')),
      body: ListView(
        physics: const OverflowOnlyScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pageHorizontal,
          AppSpacing.md,
          AppSpacing.pageHorizontal,
          32,
        ),
        children: [
          _ProfileSummary(
            name: state.currentUser!.displayName ?? state.currentUser!.name,
            churchName: membership.church.name,
            roleOrStatus: membership.isApproved
                ? membership.roleName
                : membership.status.label,
          ),
          const SizedBox(height: AppSpacing.xl),
          _MoreSection(
            title: '일반',
            child: _MoreMenuGroup(
              children: [
                if (account is ApiAuthRepository)
                  _MoreMenuItem(
                    icon: Icons.notifications_outlined,
                    title: '알림함',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            InboxScreen(service: account.notifications),
                      ),
                    ),
                  ),
                if (account is AccountRepository)
                  item(
                    '내 정보 수정',
                    Icons.person_outline,
                    () => AccountScreen(
                      user: user,
                      repository: account,
                      password: false,
                      onProfile: state.applyProfile,
                      onPasswordChanged: () =>
                          state.signOut(notice: '비밀번호를 변경했습니다. 다시 로그인해 주세요.'),
                    ),
                  ),
                _MoreMenuItem(
                  icon: Icons.how_to_reg_outlined,
                  title: '교회 가입 현황',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const MembershipStatusScreen(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final section in [('교회 관리', church), ('예배 관리', worship)])
            if (section.$2.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sectionGap),
              _MoreSection(
                title: section.$1,
                child: _MoreMenuGroup(children: section.$2),
              ),
            ],
          if (kDebugMode && hasDeveloperTools) ...[
            const SizedBox(height: AppSpacing.sectionGap),
            _DeveloperSection(
              membershipApproved: membership.isApproved,
              permissions: permissions,
            ),
          ],
          const SizedBox(height: 36),
          Semantics(
            button: true,
            label: '로그아웃',
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: state.signOut,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: const BorderSide(color: AppColors.danger),
                ),
                icon: const Icon(Icons.logout_rounded),
                label: const Text('로그아웃'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileSummary extends StatelessWidget {
  const _ProfileSummary({
    required this.name,
    required this.churchName,
    required this.roleOrStatus,
  });

  final String name;
  final String churchName;
  final String roleOrStatus;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CircleAvatar(
            radius: 26,
            backgroundColor: AppColors.primarySoft,
            child: Icon(Icons.person_outline_rounded, color: AppColors.primary),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  churchName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  roleOrStatus,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _MoreSection extends StatelessWidget {
  const _MoreSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: AppSpacing.sm),
      child,
    ],
  );
}

class _MoreMenuGroup extends StatelessWidget {
  const _MoreMenuGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var index = 0; index < children.length; index++) ...[
          children[index],
          if (index < children.length - 1) const Divider(indent: 72, height: 1),
        ],
      ],
    ),
  );
}

class _MoreMenuItem extends StatelessWidget {
  const _MoreMenuItem({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    minVerticalPadding: AppSpacing.sm,
    leading: Container(
      width: 40,
      height: 40,
      decoration: const BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.all(AppRadii.small),
      ),
      child: Icon(icon, color: AppColors.primary),
    ),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    trailing: const ExcludeSemantics(
      child: Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
    ),
  );
}

class _DeveloperSection extends StatelessWidget {
  const _DeveloperSection({
    required this.membershipApproved,
    required this.permissions,
  });

  final bool membershipApproved;
  final List<AppPermission> permissions;

  @override
  Widget build(BuildContext context) => _MoreSection(
    title: '개발 도구',
    child: Card(
      color: AppColors.surfaceMuted,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '현재 Effective Permission',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            if (permissions.isEmpty)
              Text(
                '현재 기본 기능만 이용 중입니다.',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final permission in permissions)
                    Chip(label: Text(permission.code)),
                ],
              ),
            if (membershipApproved && ApiConfig.useMockRepositories) ...[
              const SizedBox(height: AppSpacing.lg),
              Text(
                '실행 중 권한 변경 테스트',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '서버에서 권한이 갱신된 상황을 시뮬레이션합니다.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const _PermissionSwitch(permission: AppPermission.vodView),
              const _PermissionSwitch(permission: AppPermission.mediaAudioView),
              const _PermissionSwitch(permission: AppPermission.noticeView),
            ],
          ],
        ),
      ),
    ),
  );
}

class _PermissionSwitch extends StatelessWidget {
  const _PermissionSwitch({required this.permission});

  final AppPermission permission;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final baseHas = state.activeMembership!.effectivePermissions.contains(
      permission,
    );
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      title: Text('${permission.code} 임시 추가'),
      value: state.has(permission),
      onChanged: baseHas
          ? null
          : (_) => state.toggleRuntimePermission(permission),
    );
  }
}
