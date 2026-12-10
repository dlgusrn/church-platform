import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/auth/auth_repository.dart';
import '../../auth/presentation/password_reset_screen.dart';
import '../../../core/network/api_client.dart';
import '../../../core/permission/app_permission.dart';
import '../../../core/permission/app_role.dart';
import '../../../core/permission/effective_permission.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/models/user.dart';

class MembershipAdminScreen extends StatelessWidget {
  const MembershipAdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final id = state.activeMembership?.church.id;
    if (id == null || !state.has(AppPermission.memberView)) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('회원 조회 권한이 없습니다.')),
      );
    }
    return DefaultTabController(
      key: ValueKey(id),
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('가입 승인 관리'),
          bottom: const TabBar(
            tabs: [
              Tab(text: '가입 승인'),
              Tab(text: '회원 관리'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _Members(churchId: id, approved: false),
            _Members(churchId: id, approved: true),
          ],
        ),
      ),
    );
  }
}

class _Members extends StatefulWidget {
  const _Members({required this.churchId, required this.approved});
  final String churchId;
  final bool approved;

  @override
  State<_Members> createState() => _MembersState();
}

class _MembersState extends State<_Members> {
  static const _pageSize = 30;
  final _search = TextEditingController();
  Timer? _debounce;
  final _items = <ChurchMembership>[];
  int _request = 0;
  bool _loading = false;
  bool _more = false;
  bool _editing = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_request == 0) _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _filter(String _) {
    _debounce?.cancel();
    _request++;
    setState(() {
      _items.clear();
      _loading = true;
      _error = null;
    });
    _debounce = Timer(const Duration(milliseconds: 250), _load);
  }

  Future<void> _load({bool next = false}) async {
    final state = AppScope.of(context);
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      if (!next) _items.clear();
    });
    try {
      final items = widget.approved
          ? await state.membershipRepository.getApprovedMemberships(
              churchId: widget.churchId,
              query: _search.text.trim(),
              offset: _items.length,
              limit: _pageSize + 1,
            )
          : await state.getPendingMemberships();
      if (!mounted || request != _request) return;
      _more = widget.approved && items.length > _pageSize;
      _items.addAll(widget.approved ? items.take(_pageSize) : items);
    } catch (_) {
      if (mounted && request == _request) _error = '회원 목록을 불러오지 못했습니다.';
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _remove(ChurchMembership member) async {
    if (_editing) return;
    final state = AppScope.of(context);
    final name = member.applicantDisplayName ?? member.applicantName ?? '회원';
    final church = member.church.name;
    final login = member.applicantLoginId;
    setState(() => _editing = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('교회 소속 해제'),
          content: Text(
            '$name${login == null ? "" : " ($login)"}님의 $church 소속을 해제하시겠습니까?\n\n'
            '이 교회의 역할과 권한이 사라지며 다시 가입하려면 승인이 필요합니다. 계정과 다른 교회 소속은 유지됩니다.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text(
                '소속 해제',
                style: TextStyle(color: AppColors.danger),
              ),
            ),
          ],
        ),
      );
      if (!mounted ||
          confirmed != true ||
          state.activeMembership?.church.id != widget.churchId)
        return;
      await state.membershipRepository.remove(
        churchId: widget.churchId,
        membershipId: member.id,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$name님의 $church 소속을 해제했습니다.')));
      await _load();
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException && error.statusCode == 403
          ? '이 회원의 소속을 해제할 권한이 없습니다.'
          : '소속 해제 결과를 확인하지 못했습니다. 회원 목록을 새로고침해 주세요.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> _manage(ChurchMembership member) async {
    final state = AppScope.of(context);
    setState(() => _editing = true);
    try {
      if (state.has(AppPermission.roleView))
        await state.loadRolesForActiveChurch();
      if (!mounted) return;
      if (member.isApproved) {
        final permissions = await state.membershipRepository.getPermissions(
          member.id,
        );
        member = member.copyWith(
          addedPermissions: permissions.grantedPermissions,
          excludedPermissions: permissions.deniedPermissions,
        );
      }
      if (!mounted || state.activeMembership?.church.id != widget.churchId)
        return;
      state.membershipError = null;
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => _MembershipManagementSheet(membership: member),
      );
      if (mounted && saved == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              member.isApproved ? '회원 역할과 권한을 저장했습니다.' : '가입 요청을 처리했습니다.',
            ),
          ),
        );
        await _load();
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('회원 정보를 불러오지 못했습니다. 다시 시도해주세요.')),
        );
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final editable = widget.approved
        ? state.has(AppPermission.permissionManage) &&
              state.has(AppPermission.roleView)
        : state.has(AppPermission.memberManage);
    return Column(
      children: [
        if (widget.approved)
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _search,
              maxLength: 150,
              onChanged: _filter,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '이름, 이메일, 휴대전화 검색',
                counterText: '',
              ),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageHorizontal,
                12,
                AppSpacing.pageHorizontal,
                32,
              ),
              itemCount: _items.length + 1,
              itemBuilder: (context, index) {
                if (index == _items.length) {
                  if (_loading)
                    return const Center(child: CircularProgressIndicator());
                  if (_error != null)
                    return TextButton(
                      onPressed: () => _load(next: _items.isNotEmpty),
                      child: Text('$_error 다시 시도'),
                    );
                  if (_more)
                    return TextButton(
                      onPressed: () => _load(next: true),
                      child: const Text('회원 더 보기'),
                    );
                  if (_items.isEmpty)
                    return Center(
                      child: Text(
                        !widget.approved
                            ? '승인 대기 중인 가입 요청이 없습니다.'
                            : _search.text.trim().isEmpty
                            ? '승인된 회원이 없습니다.'
                            : '검색 결과가 없습니다.',
                      ),
                    );
                  return const SizedBox.shrink();
                }
                final m = _items[index];
                final self = m.userId == state.currentUser?.id;
                final canEdit = editable && !self;
                final account = state.authRepository;
                final reset =
                    !self &&
                    state.currentUser?.isPlatformAdmin == true &&
                    account is PasswordResetRepository;
                final remove =
                    widget.approved &&
                    !self &&
                    state.has(AppPermission.memberManage);
                final date = m.requestedAt
                    .toLocal()
                    .toString()
                    .split(' ')
                    .first;
                return Card(
                  child: ListTile(
                    title: Text(
                      '${m.applicantDisplayName ?? m.applicantName ?? "회원"}${self ? " (나)" : ""}',
                    ),
                    subtitle: Text(
                      [
                        if (m.applicantLoginId?.isNotEmpty == true)
                          m.applicantLoginId!,
                        if (widget.approved)
                          (m.role?.name ?? '역할 미지정')
                        else
                          '가입 신청 $date',
                      ].join('\n'),
                    ),
                    trailing: reset || remove
                        ? PopupMenuButton<String>(
                            tooltip: '회원 관리 메뉴',
                            enabled: !_editing,
                            onSelected: (action) {
                              if (action == 'remove') {
                                _remove(m);
                              } else if (reset) {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PasswordResetScreen(
                                      repository:
                                          account as PasswordResetRepository,
                                      issue: true,
                                      identifier: m.applicantLoginId ?? '',
                                      name: m.applicantName ?? '',
                                    ),
                                  ),
                                );
                              }
                            },
                            itemBuilder: (_) => [
                              if (reset)
                                const PopupMenuItem(
                                  value: 'reset',
                                  child: Text('비밀번호 초기화'),
                                ),
                              if (remove)
                                const PopupMenuItem(
                                  value: 'remove',
                                  child: Text('소속 해제'),
                                ),
                            ],
                          )
                        : canEdit
                        ? const Icon(Icons.chevron_right)
                        : null,
                    onTap: canEdit && !_editing ? () => _manage(m) : null,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _MembershipManagementSheet extends StatefulWidget {
  const _MembershipManagementSheet({required this.membership});
  final ChurchMembership membership;
  @override
  State<_MembershipManagementSheet> createState() =>
      _MembershipManagementSheetState();
}

class _MembershipManagementSheetState
    extends State<_MembershipManagementSheet> {
  AppRole? _role;
  final Set<AppPermission> _added = {};
  final Set<AppPermission> _excluded = {};
  bool _submitting = false;
  bool _initialized = false;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final roles = state.roles;
    if (!_initialized && roles.isNotEmpty) {
      _initialized = true;
      _role = roles
          .where((role) => role.id == widget.membership.role?.id)
          .firstOrNull;
      if (!widget.membership.isApproved) {
        _role ??= roles
            .where((r) => r.code == 'member' || r.id == 'member')
            .firstOrNull;
      }
      _added.addAll(widget.membership.addedPermissions);
      _excluded.addAll(widget.membership.excludedPermissions);
    }
    final effective = EffectivePermission.calculate(
      rolePermissions: _role?.defaultPermissions ?? const {},
      addedPermissions: _added,
      excludedPermissions: _excluded,
    ).toList()..sort((a, b) => a.code.compareTo(b.code));
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.88,
          minChildSize: 0.6,
          maxChildSize: 0.95,
          builder: (context, controller) => ListView(
            controller: controller,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD7DDDA),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                '${widget.membership.applicantDisplayName ?? widget.membership.applicantName ?? widget.membership.church.name} · ${widget.membership.isApproved ? '역할 및 권한' : '가입 관리'}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 22),
              DropdownButtonFormField<AppRole>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: '역할'),
                items: [
                  for (final role in roles)
                    DropdownMenuItem(value: role, child: Text(role.name)),
                ],
                onChanged: _submitting
                    ? null
                    : (role) => setState(() => _role = role),
              ),
              const SizedBox(height: 20),
              _PermissionCodes(
                title: '역할 기본 권한',
                permissions: _role?.defaultPermissions ?? const {},
              ),
              const SizedBox(height: 12),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  '개인별 추가 권한',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('${_added.length}개 선택'),
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final permission in AppPermission.values.where(
                        (p) => p != AppPermission.liveAccess,
                      ))
                        FilterChip(
                          label: Text(
                            permission.label,
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: _added.contains(permission),
                          onSelected: _submitting
                              ? null
                              : (selected) => setState(() {
                                  if (selected) {
                                    _added.add(permission);
                                    _excluded.remove(permission);
                                  } else {
                                    _added.remove(permission);
                                  }
                                }),
                        ),
                    ],
                  ),
                ],
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  '개인별 제외 권한',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('${_excluded.length}개 선택'),
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final permission in AppPermission.values.where(
                        (p) => p != AppPermission.liveAccess,
                      ))
                        FilterChip(
                          label: Text(
                            permission.label,
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: _excluded.contains(permission),
                          onSelected: _submitting
                              ? null
                              : (selected) => setState(() {
                                  if (selected) {
                                    _excluded.add(permission);
                                    _added.remove(permission);
                                  } else {
                                    _excluded.remove(permission);
                                  }
                                }),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _PermissionCodes(
                title: '최종 적용 권한',
                permissions: effective.toSet(),
              ),
              const SizedBox(height: 24),
              if ((widget.membership.isApproved &&
                      state.has(AppPermission.permissionManage)) ||
                  (!widget.membership.isApproved &&
                      state.has(AppPermission.memberManage)))
                FilledButton(
                  onPressed: _submitting || _role == null
                      ? null
                      : () async {
                          setState(() => _submitting = true);
                          final success = widget.membership.isApproved
                              ? await state.updateMembershipPermissions(
                                  membership: widget.membership,
                                  role: _role!,
                                  addedPermissions: _added,
                                  excludedPermissions: _excluded,
                                )
                              : await state.approveMembership(
                                  membership: widget.membership,
                                  role: _role!,
                                  addedPermissions: _added,
                                  excludedPermissions: _excluded,
                                );
                          if (!context.mounted) return;
                          if (success) {
                            Navigator.of(context).pop(true);
                          } else {
                            setState(() => _submitting = false);
                          }
                        },
                  child: Text(widget.membership.isApproved ? '권한 저장' : '승인'),
                ),
              if (!widget.membership.isApproved &&
                  state.has(AppPermission.memberManage))
                const SizedBox(height: 10),
              if (!widget.membership.isApproved &&
                  state.has(AppPermission.memberManage))
                OutlinedButton(
                  onPressed: _submitting
                      ? null
                      : () async {
                          setState(() => _submitting = true);
                          final success = await state.rejectMembership(
                            widget.membership,
                          );
                          if (!context.mounted) return;
                          if (success) {
                            Navigator.of(context).pop(true);
                          } else {
                            setState(() => _submitting = false);
                          }
                        },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadii.control,
                    ),
                  ),
                  child: const Text('거절'),
                ),
              if (state.membershipError != null) ...[
                const SizedBox(height: 10),
                Text(
                  state.membershipError!,
                  style: const TextStyle(color: AppColors.danger),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionCodes extends StatelessWidget {
  const _PermissionCodes({required this.title, required this.permissions});
  final String title;
  final Set<AppPermission> permissions;
  @override
  Widget build(BuildContext context) {
    final sorted =
        permissions.where((p) => p != AppPermission.liveAccess).toList()
          ..sort((a, b) => a.code.compareTo(b.code));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        if (sorted.isEmpty)
          const Text('없음', style: TextStyle(color: AppColors.textSecondary))
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final permission in sorted)
                Chip(
                  label: Text(
                    permission.label,
                    style: const TextStyle(fontSize: 11),
                  ),
                  side: BorderSide.none,
                  backgroundColor: AppColors.surface,
                ),
            ],
          ),
      ],
    );
  }
}
