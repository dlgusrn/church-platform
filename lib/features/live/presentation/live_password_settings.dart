import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/models/church.dart';
import '../data/live_access_service.dart';

class LivePasswordSettings extends StatefulWidget {
  const LivePasswordSettings({
    super.key,
    required this.church,
    required this.service,
  });
  final Church church;
  final LiveAccessService service;

  @override
  State<LivePasswordSettings> createState() => _LivePasswordSettingsState();
}

class _LivePasswordSettingsState extends State<LivePasswordSettings> {
  final _password = TextEditingController();
  bool? _configured;
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final configured = await widget.service.hasPassword(widget.church.id);
      if (mounted) setState(() => _configured = configured);
    } catch (_) {
      if (mounted) setState(() => _error = '설정을 불러오지 못했습니다.');
    }
  }

  Future<void> _save({bool remove = false}) async {
    if (_busy) return;
    if (remove) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('공통 비밀번호를 해제할까요?'),
          content: const Text('승인 대기 회원은 모든 생방송에 새로 입장할 수 없게 됩니다.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('해제'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    } else if (_password.text.length != 6) {
      setState(() => _error = '숫자 6자리를 입력해주세요.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final configured = await widget.service.setPassword(
        widget.church.id,
        remove ? null : _password.text,
      );
      if (!mounted) return;
      _password.clear();
      setState(() {
        _configured = configured;
        _hidden = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            configured ? '교회 공통 방송 비밀번호를 저장했습니다.' : '공통 비밀번호를 해제했습니다.',
          ),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _error = '저장하지 못했습니다. 권한과 연결 상태를 확인해주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('교회 공통 방송 비밀번호')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            widget.church.name,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          const Text(
            '현재 방송과 앞으로 등록할 모든 생방송에 적용됩니다. 승인 회원은 바로 시청합니다. 승인 대기 회원은 공통 비밀번호가 설정된 경우에만 입장할 수 있습니다.',
          ),
          const SizedBox(height: 24),
          if (_configured == null && _error == null)
            const LinearProgressIndicator(),
          if (_configured != null) ...[
            Text(_configured! ? '현재 상태 · 설정됨' : '현재 상태 · 미설정'),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              enabled: !_busy,
              obscureText: _hidden,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: InputDecoration(
                labelText: _configured! ? '새 비밀번호 (숫자 6자리)' : '비밀번호 (숫자 6자리)',
                suffixIcon: IconButton(
                  tooltip: _hidden ? '비밀번호 보기' : '비밀번호 숨기기',
                  onPressed: () => setState(() => _hidden = !_hidden),
                  icon: Icon(
                    _hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
          ],
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 16),
          if (_configured == null && _error != null)
            TextButton(onPressed: _load, child: const Text('다시 시도')),
          if (_configured != null)
            FilledButton(
              onPressed: _busy ? null : () => _save(),
              child: Text(_busy ? '저장 중…' : '저장'),
            ),
          if (_configured == true)
            TextButton(
              onPressed: _busy ? null : () => _save(remove: true),
              child: const Text('공통 비밀번호 해제'),
            ),
        ],
      ),
    ),
  );
}
