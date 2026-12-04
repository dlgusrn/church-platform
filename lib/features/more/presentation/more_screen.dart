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
import '../../church/data/church_repository.dart';
import '../../church/presentation/church_profile_screen.dart';
import '../../church/presentation/membership_admin_screen.dart';
import '../../church/presentation/role_admin_screen.dart';
import '../../church/presentation/membership_status_screen.dart';
import '../../church/presentation/membership_status_view.dart';
import '../../home/presentation/live_broadcast_admin_screen.dart';
import '../../home/presentation/worship_schedule_admin_screen.dart';
import '../../notices/presentation/notices_screen.dart';
import '../../popup_notices/presentation/popup_notice_admin_screen.dart';
import '../../video/presentation/youtube_registration_screen.dart';
import '../../video/presentation/synology_import_screen.dart';
import '../../video/presentation/video_review_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final membership = state.currentChurchMembership!;
    final account = state.authRepository;
    final directory = state.churchRepository;
    final user = state.currentUser!;
    final canSwitch =
        user.isPlatformAdmin || state.approvedMemberships.length > 1;
    final permissions = state.effectivePermissions.toList()
      ..sort((a, b) => a.code.compareTo(b.code));
    final hasManagement = state.hasAny({
      AppPermission.roleView,
      AppPermission.memberView,
      AppPermission.scheduleManage,
      AppPermission.liveManage,
      AppPermission.popupNoticeManage,
      AppPermission.mediaVideoManage,
    });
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
            name: state.currentUser!.name,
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
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => InboxScreen(service: account.notifications),
                    )),
                  ),
                if (membership.isApproved &&
                    directory is ManagedChurchRepository)
                  _MoreMenuItem(
                    icon: Icons.church_outlined,
                    title: '교회 정보',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ChurchProfileScreen(
                          churchId: membership.church.id,
                          repository: directory,
                          onSaved: () async {
                            await state.refreshHomeAndMembership();
                            await state.loadCatalogs();
                          },
                        ),
                      ),
                    ),
                  ),
                if (account is AccountRepository)
                  for (final password in [false, true])
                    _MoreMenuItem(
                      icon: password
                          ? Icons.lock_outline
                          : Icons.person_outline,
                      title: password ? '비밀번호 변경' : '내 정보 수정',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => AccountScreen(
                            user: user,
                            repository: account,
                            password: password,
                            onProfile: state.applyProfile,
                            onPasswordChanged: () => state.signOut(
                              notice: '비밀번호를 변경했습니다. 다시 로그인해 주세요.',
                            ),
                          ),
                        ),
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
                if (canSwitch)
                  _MoreMenuItem(
                    icon: Icons.swap_horiz_rounded,
                    title: user.isPlatformAdmin ? '전체 교회 관리 및 변경' : '교회 변경',
                    subtitle: membership.church.name,
                    onTap: state.requestChurchSelection,
                  ),
                if (state.has(AppPermission.noticeView))
                  _MoreMenuItem(
                    icon: Icons.campaign_outlined,
                    title: '공지사항',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const NoticesScreen(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (hasManagement) ...[
            const SizedBox(height: AppSpacing.sectionGap),
            _MoreSection(
              title: '교회 관리',
              child: _MoreMenuGroup(
                children: [
                  if (user.isPlatformAdmin &&
                      account is PasswordResetRepository)
                    _MoreMenuItem(
                      icon: Icons.lock_reset_rounded,
                      title: '회원 비밀번호 초기화',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PasswordResetScreen(
                            repository: account as PasswordResetRepository,
                            issue: true,
                          ),
                        ),
                      ),
                    ),
                  if (state.has(AppPermission.memberView))
                    _MoreMenuItem(
                      icon: Icons.people_outline_rounded,
                      title: '회원 및 가입 승인 관리',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const MembershipAdminScreen(),
                        ),
                      ),
                    ),
                  if (state.has(AppPermission.roleView))
                    _MoreMenuItem(
                      icon: Icons.admin_panel_settings_outlined,
                      title: '역할 및 권한 관리',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RoleAdminScreen(
                            repository: state.roleRepository,
                            churchId: membership.church.id,
                            churchName: membership.church.name,
                            ownRoleId: membership.role?.id,
                            allowed: state.effectivePermissions,
                          ),
                        ),
                      ),
                    ),
                  if (state.has(AppPermission.scheduleManage))
                    _MoreMenuItem(
                      icon: Icons.event_note_outlined,
                      title: '예배 일정 관리',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const WorshipScheduleAdminScreen(),
                        ),
                      ),
                    ),
                  if (state.has(AppPermission.liveManage))
                    _MoreMenuItem(
                      icon: Icons.live_tv_outlined,
                      title: 'LIVE 방송 관리',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const LiveBroadcastAdminScreen(),
                        ),
                      ),
                    ),
                  if (state.has(AppPermission.popupNoticeManage))
                    _MoreMenuItem(
                      icon: Icons.campaign_outlined,
                      title: '팝업공지 관리',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PopupNoticeAdminScreen(),
                        ),
                      ),
                    ),
                  if (state.has(AppPermission.mediaVideoManage))
                    _MoreMenuItem(
                      icon: Icons.video_library_outlined,
                      title: '영상 관리',
                      subtitle: 'YouTube 등록 · NAS 영상 가져오기',
                      onTap: () => showModalBottomSheet<void>(
                        context: context,
                        builder: (sheetContext) => SafeArea(
                          child: Wrap(
                            children: [
                              ListTile(
                                title: const Text('YouTube 영상 등록'),
                                onTap: () {
                                  Navigator.pop(sheetContext);
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          const YouTubeRegistrationScreen(),
                                    ),
                                  );
                                },
                              ),
                              ListTile(
                                title: const Text('영상 검수 및 공개'),
                                onTap: () {
                                  Navigator.pop(sheetContext);
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => const VideoReviewScreen(),
                                    ),
                                  );
                                },
                              ),
                              ListTile(
                                title: const Text('NAS 영상 가져오기'),
                                onTap: () {
                                  Navigator.pop(sheetContext);
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          const SynologyImportScreen(),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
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
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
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
    subtitle: subtitle == null
        ? null
        : Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis),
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
