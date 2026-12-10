import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/permission/app_permission.dart';

class AdminToolScreen extends StatefulWidget {
  const AdminToolScreen({
    super.key,
    required this.client,
    required this.churchId,
    required this.churchName,
    required this.allowed,
    required this.history,
  });
  final ApiClient client;
  final String churchId, churchName;
  final Set<AppPermission> allowed;
  final bool history;
  @override
  State<AdminToolScreen> createState() => _AdminToolState();
}

class _AdminToolState extends State<AdminToolScreen> {
  String get base => '/api/v1/churches/${widget.churchId}';
  late final data = widget.client.get(
    '$base/${widget.history ? 'admin-events' : 'roles'}',
  );
  final fields = List.generate(4, (_) => TextEditingController());
  int? role;
  final selected = <String>{};
  bool busy = false;
  String? error;
  @override
  void dispose() {
    for (final field in fields) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> save(List roles) async {
    final [name, email, password, confirm] = fields.map((c) => c.text).toList();
    if (name.trim().isEmpty ||
        !email.contains('@') ||
        password.length < 8 ||
        password != confirm) {
      setState(() => error = '이름, 이메일과 비밀번호(8자 이상), 비밀번호 확인을 확인해주세요.');
      return;
    }
    final defaults = Set<String>.from(
      roles.firstWhere((r) => r['id'] == role)['permissions'],
    );
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.client.post(
        '$base/administrators',
        body: {
          'account': {
            'name': name.trim(),
            'email': email.trim(),
            'password': password,
          },
          'role_id': role,
          'granted_permissions': selected.difference(defaults).toList(),
          'denied_permissions': defaults.difference(selected).toList(),
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('관리자를 등록했습니다.')));
      Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          error = e is ApiException ? e.message : '등록하지 못했습니다. 연결 상태를 확인해주세요.';
        });
    }
  }

  Widget history(List rows) {
    const labels = {
      'churches': '교회',
      'church_memberships': '회원',
      'live_broadcasts': '방송',
      'notices': '공지',
      'popup_notices': '팝업',
      'worship_schedules': '일정',
      'roles': '역할',
    };
    if (rows.isEmpty) return const Center(child: Text('이력이 없습니다.'));
    return SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          horizontalMargin: 16,
          columnSpacing: 16,
          columns: [
            for (final label in ['일시 (한국)', '작업자', '대상', '작업'])
              DataColumn(label: Text(label)),
          ],
          rows: [
            for (final r in rows)
              DataRow(
                cells: [
                  DataCell(
                    Text(
                      DateTime.parse(r['created_at'])
                          .toUtc()
                          .add(const Duration(hours: 9))
                          .toString()
                          .substring(0, 16),
                    ),
                  ),
                  DataCell(Text(r['actor'])),
                  DataCell(
                    Text(
                      "${labels[r['resource']] ?? r['resource']} #${r['target_id']}",
                    ),
                  ),
                  DataCell(Text(r['action'])),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget editor(List roles) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Column(
      children: [
        for (int i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: TextField(
              controller: fields[i],
              enabled: !busy,
              obscureText: i >= 2,
              autocorrect: false,
              enableSuggestions: i < 2,
              keyboardType: i == 1 ? TextInputType.emailAddress : null,
              decoration: InputDecoration(
                labelText: ['이름', '이메일', '비밀번호 (8자 이상)', '비밀번호 확인'][i],
              ),
            ),
          ),
        DropdownButtonFormField<int>(
          decoration: const InputDecoration(labelText: '등급'),
          items: [
            for (final r in roles)
              DropdownMenuItem<int>(value: r['id'], child: Text(r['name'])),
          ],
          onChanged: busy
              ? null
              : (id) => setState(() {
                  role = id;
                  final defaults =
                      roles.firstWhere((r) => r['id'] == id)['permissions']
                          as List;
                  selected
                    ..clear()
                    ..addAll(
                      widget.allowed
                          .map((p) => p.code)
                          .where(defaults.contains),
                    );
                }),
        ),
        if (role != null)
          ExpansionTile(
            title: const Text('개별 권한'),
            children: [
              for (final p in widget.allowed)
                CheckboxListTile(
                  title: Text(p.label),
                  value: selected.contains(p.code),
                  onChanged: busy
                      ? null
                      : (on) => setState(() {
                          if (on == true) {
                            selected.add(p.code);
                          } else {
                            selected.remove(p.code);
                          }
                        }),
                ),
            ],
          ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        FilledButton(
          onPressed: busy || role == null ? null : () => save(roles),
          child: const Text('등록'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('${widget.churchName} · ${widget.history ? '이력' : '관리자 등록'}'),
    ),
    body: FutureBuilder<dynamic>(
      future: data,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return const Center(child: Text('목록을 불러오지 못했습니다.'));
        if (!snapshot.hasData)
          return const Center(child: CircularProgressIndicator());
        return widget.history ? history(snapshot.data) : editor(snapshot.data);
      },
    ),
  );
}
