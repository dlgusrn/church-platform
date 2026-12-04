import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/permission/app_permission.dart';
import '../../../core/permission/app_role.dart';
import '../../../core/permission/role_repository.dart';

class RoleAdminScreen extends StatefulWidget {
  const RoleAdminScreen({
    super.key,
    required this.repository,
    required this.churchId,
    required this.churchName,
    required this.ownRoleId,
    required this.allowed,
  });
  final RoleRepository repository;
  final String churchId, churchName;
  final String? ownRoleId;
  final Set<AppPermission> allowed;

  @override
  State<RoleAdminScreen> createState() => _RoleAdminScreenState();
}

class _RoleAdminScreenState extends State<RoleAdminScreen> {
  late Future<List<AppRole>> roles = widget.repository.getRoles(
    widget.churchId,
  );

  ManagedRoleRepository? get manager {
    final repo = widget.repository;
    return repo is ManagedRoleRepository &&
            widget.allowed.contains(AppPermission.roleManage)
        ? repo
        : null;
  }

  void reload() {
    final next = widget.repository.getRoles(widget.churchId);
    setState(() {
      roles = next;
    });
  }

  Future<void> open([AppRole? role, bool copy = false]) async {
    final editable =
        manager != null &&
        (role == null ||
            copy ||
            (!role.isSystem &&
                role.id != widget.ownRoleId &&
                widget.allowed.containsAll(role.defaultPermissions)));
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _RoleEditor(
          churchId: widget.churchId,
          role: role,
          copy: copy,
          allowed: widget.allowed,
          manager: editable ? manager : null,
        ),
      ),
    );
    if (mounted && changed == true) reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('역할 및 권한 관리'),
      actions: [
        if (manager != null)
          IconButton(
            tooltip: '역할 추가',
            icon: const Icon(Icons.add),
            onPressed: () => open(),
          ),
      ],
    ),
    body: FutureBuilder<List<AppRole>>(
      future: roles,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return Center(
            child: TextButton(
              onPressed: reload,
              child: const Text('역할 목록 다시 불러오기'),
            ),
          );
        if (!snapshot.hasData)
          return const Center(child: CircularProgressIndicator());
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              widget.churchName,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              manager == null
                  ? '역할을 선택하면 기본 권한을 확인할 수 있습니다.'
                  : '기본 역할은 복사해서 사용하세요. 회원에게 역할을 지정하려면 회원 및 가입 승인 관리로 이동하세요.',
            ),
            for (final system in [true, false]) ...[
              const SizedBox(height: 24),
              Text(
                system ? '기본 역할' : '교회 전용 역할',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (!system && !snapshot.data!.any((r) => !r.isSystem))
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('등록된 교회 전용 역할이 없습니다.'),
                ),
              for (final role in snapshot.data!.where(
                (r) => r.isSystem == system,
              ))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(role.name),
                  subtitle: Text(
                    '권한 ${role.defaultPermissions.length}개${role.id == widget.ownRoleId ? ' · 내 역할' : ''}',
                  ),
                  onTap: () => open(role),
                  trailing: manager == null
                      ? const Icon(Icons.chevron_right)
                      : IconButton(
                          tooltip: '${role.name} 복사',
                          icon: const Icon(Icons.copy_outlined),
                          onPressed: () => open(role, true),
                        ),
                ),
            ],
          ],
        );
      },
    ),
  );
}

class _RoleEditor extends StatefulWidget {
  const _RoleEditor({
    required this.churchId,
    required this.role,
    required this.copy,
    required this.allowed,
    required this.manager,
  });
  final String churchId;
  final AppRole? role;
  final bool copy;
  final Set<AppPermission> allowed;
  final ManagedRoleRepository? manager;
  @override
  State<_RoleEditor> createState() => _RoleEditorState();
}

class _RoleEditorState extends State<_RoleEditor> {
  String? get id => widget.copy ? null : widget.role?.id;
  late String name = widget.copy ? '' : widget.role?.name ?? '';
  late final selected = {...?widget.role?.defaultPermissions}
    ..removeWhere((p) => widget.copy && !widget.allowed.contains(p));
  bool busy = false;
  String query = '';

  Future<void> submit({bool delete = false}) async {
    if (busy || widget.manager == null) return;
    if (id != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(delete ? '역할 삭제' : '역할 변경'),
          content: Text(
            delete
                ? '‘${widget.role!.name}’ 역할을 삭제하시겠습니까?'
                : '이 역할을 사용하는 모든 회원에게 변경 사항이 적용됩니다. 회원별로 추가하거나 제외한 권한은 유지됩니다.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(delete ? '삭제' : '변경'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    setState(() => busy = true);
    try {
      if (delete) {
        await widget.manager!.deleteRole(widget.churchId, id!);
      } else {
        await widget.manager!.saveRole(
          widget.churchId,
          id,
          name.trim(),
          selected,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is ApiException ? error.message : '처리하지 못했습니다. 다시 시도해 주세요.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final readOnly = widget.manager == null;
    final options = AppPermission.values.where(
      (p) =>
          (readOnly ? selected.contains(p) : widget.allowed.contains(p)) &&
          (p.label.contains(query) || p.code.contains(query.toLowerCase())),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          readOnly
              ? '역할 상세'
              : id == null
              ? '역할 추가'
              : '역할 수정',
        ),
        actions: [
          if (!readOnly && id != null)
            IconButton(
              tooltip: '역할 삭제',
              icon: const Icon(Icons.delete_outline),
              onPressed: busy ? null : () => submit(delete: true),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (readOnly)
            Text(name, style: Theme.of(context).textTheme.titleLarge)
          else
            TextFormField(
              initialValue: name,
              maxLength: 100,
              enabled: !busy,
              decoration: const InputDecoration(labelText: '역할 이름'),
              onChanged: (v) => setState(() => name = v),
            ),
          if (widget.copy) Text('‘${widget.role!.name}’에서 내가 가진 권한만 복사했습니다.'),
          const SizedBox(height: 16),
          Text(
            '기본 권한 ${selected.length}개',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
              hintText: '권한 검색',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => query = v.trim()),
          ),
          for (final p in options)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(p.label),
              value: selected.contains(p),
              onChanged: readOnly || busy
                  ? null
                  : (v) => setState(() {
                      if (v == true) {
                        selected.add(p);
                      } else {
                        selected.remove(p);
                      }
                    }),
            ),
        ],
      ),
      bottomNavigationBar: readOnly
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: FilledButton(
                  onPressed: busy || name.trim().isEmpty
                      ? null
                      : () => submit(),
                  child: Text(busy ? '처리 중' : '저장'),
                ),
              ),
            ),
    );
  }
}
