import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/api_client.dart';
import '../work/expenses/expense_repository.dart';
import '../work/expenses/expense_screen.dart';

class Notifications {
  Notifications(this.client);
  final ApiClient client;
  static const channel = MethodChannel('church_app/push');
  String get platform =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  String get key => 'push.v1/${client.baseUri}';
  String? _user;
  int _generation = 0;

  Future<Map<String, dynamic>> inbox() async =>
      await client.get('/api/v1/notifications') as Map<String, dynamic>;
  Future<String?> read(int id) async {
    final response = await client.post('/api/v1/notifications/$id/read');
    return response['content'] as String?;
  }

  Future<bool> enabled() async {
    final prefs = await SharedPreferences.getInstance();
    return _user != null && prefs.getString('$key/user') == _user;
  }

  Future<void> sync(String user) async {
    _user = user;
    final generation = ++_generation;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (generation != _generation) return;
      final owner = prefs.getString('$key/user');
      if (owner == user) {
        await _register(false, generation);
      } else if (owner != null) {
        await disable();
      }
    } catch (_) {
      // Notification availability must not interrupt login or home refresh.
    }
  }

  Future<void> enable() => _register(true, ++_generation);

  Future<void> _register(bool prompt, int generation) async {
    final token = await channel
        .invokeMethod<String>('token', {'prompt': prompt})
        .timeout(const Duration(seconds: 30));
    if (token == null || token.isEmpty) throw StateError('missing token');
    final prefs = await SharedPreferences.getInstance();
    var installation = prefs.getString('$key/id');
    if (installation == null) {
      final random = Random.secure();
      installation = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await prefs.setString('$key/id', installation);
    }
    if (generation != _generation || _user == null) return;
    await client.post(
      '/api/v1/notifications/devices',
      body: {
        'installation': installation,
        'platform': platform,
        'token': token,
      },
    );
    if (generation == _generation && _user != null)
      await prefs.setString('$key/user', _user!);
  }

  Future<void> disable() async {
    ++_generation;
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('$key/id');
    if (id != null)
      await client.post(
        '/api/v1/notifications/devices/remove',
        body: {'installation': id},
      );
    await prefs.remove('$key/user');
  }

  Future<void> logout() async {
    _user = null;
    ++_generation;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey('$key/user')) {
        await prefs.setString('$key/user', '');
        await disable().timeout(const Duration(seconds: 3));
      }
    } catch (_) {
      // Retry pending removal on next sign-in.
    }
  }
}

class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key, required this.service});
  final Notifications service;
  @override
  State<InboxScreen> createState() => _InboxState();
}

class _InboxState extends State<InboxScreen> {
  List<dynamic> items = [];
  bool ready = false, enabled = false, busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.service.inbox();
      final on = await widget.service.enabled();
      if (mounted)
        setState(() {
          items = data['items'] as List;
          ready = data[widget.service.platform] == true;
          enabled = on;
        });
    } catch (_) {
      if (mounted) setState(() => error = '알림을 불러오지 못했습니다. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> toggle(bool value) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (value) {
        await widget.service.enable();
      } else {
        await widget.service.disable();
      }
      if (mounted) setState(() => enabled = value);
    } catch (_) {
      if (mounted)
        setState(() => error = '알림 설정을 저장하지 못했습니다. 기기의 알림 권한과 서버 연결을 확인해 주세요.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> open(Map<String, dynamic> item) async {
    String? content;
    try {
      content = await widget.service.read(item['id'] as int);
      if (!mounted) return;
      setState(() => item['read'] = true);
      if (item['kind'] == 'expense') {
        final repo = ExpenseRepository(widget.service.client);
        final church = item['church_id'].toString();
        final row = await repo.detail(church, item['source_id']);
        if (!mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                ExpenseDetail(repo: repo, church: church, initial: row),
          ),
        );
        if (mounted) await load();
        return;
      }
    } catch (_) {
      if (mounted) setState(() => error = '알림을 열 수 없습니다. 목록을 새로고침해 주세요.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(item['title']),
        content: Text(
          [
            '${item["church"]}',
            item['body'],
            if (content != null) content,
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('확인'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('알림함'),
      actions: [
        IconButton(
          tooltip: '새로고침',
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('이 기기에서 푸시 알림 받기'),
              subtitle: Text(
                ready
                    ? '공지, 생방송, 가입 승인, 지출결의 알림을 받습니다.'
                    : '휴대폰 푸시 발송 준비 중입니다. 새 소식은 알림함에서 확인할 수 있습니다.',
              ),
              value: enabled,
              onChanged: busy || (!ready && !enabled) ? null : toggle,
            ),
            const Divider(),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (!busy && error == null && items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: Text('받은 알림이 없습니다.')),
              ),
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(switch (item['kind']) {
                  'live' => Icons.live_tv,
                  'approval' => Icons.how_to_reg,
                  'expense' => Icons.receipt_long_outlined,
                  _ => Icons.campaign_outlined,
                }),
                title: Text(
                  '${item["title"]} · ${item["church"]}',
                  style: TextStyle(
                    fontWeight: item['read'] == true
                        ? FontWeight.normal
                        : FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  '${item["body"]}\n${DateTime.parse(item["created_at"]).toLocal().toString().substring(0, 16)}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: item['read'] == true
                    ? null
                    : Icon(
                        Icons.circle,
                        size: 10,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                onTap: () => open(item as Map<String, dynamic>),
              ),
          ],
        ),
      ),
    ),
  );
}
