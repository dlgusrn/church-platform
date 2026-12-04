import 'package:flutter/material.dart';

import '../../../core/auth/auth_repository.dart';
import '../../../core/network/api_client.dart';

class PasswordResetScreen extends StatefulWidget {
  const PasswordResetScreen({
    super.key,
    required this.repository,
    this.issue = false,
    this.identifier = '',
    this.name = '',
  });
  final PasswordResetRepository repository;
  final bool issue;
  final String identifier, name;

  @override
  State<PasswordResetScreen> createState() => _PasswordResetScreenState();
}

class _PasswordResetScreenState extends State<PasswordResetScreen> {
  final form = GlobalKey<FormState>();
  late String identifier = widget.identifier, name = widget.name;
  String password = '', code = '';
  String? issued, error;
  bool busy = false;

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (widget.issue) {
        final result = await widget.repository.issueReset(
          identifier.trim(),
          name.trim(),
          password,
        );
        if (mounted)
          setState(() {
            issued = result;
            password = '';
          });
      } else {
        await widget.repository.completeReset(
          identifier.trim(),
          code.trim(),
          password,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('비밀번호가 변경되었습니다. 새 비밀번호로 로그인해 주세요.')),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted)
        setState(
          () => error = e is ApiException
              ? e.message
              : '요청을 처리하지 못했습니다. 연결을 확인해 주세요.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(
    String label,
    ValueChanged<String> changed, {
    String initial = '',
    bool secret = false,
    String? Function(String)? validate,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      initialValue: initial,
      enabled: !busy,
      obscureText: secret,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: label),
      onChanged: changed,
      validator: (value) => value == null || value.trim().isEmpty
          ? '입력해 주세요.'
          : validate?.call(value),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final issue = widget.issue;
    return Scaffold(
      appBar: AppBar(title: Text(issue ? '회원 비밀번호 초기화' : '비밀번호 재설정')),
      body: SafeArea(
        child: Form(
          key: form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (issued != null) ...[
                  Text(
                    '$name · $identifier',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 20),
                  SelectableText(
                    issued!,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '본인 확인 후 회원에게만 전달해 주세요. 코드는 발급 후 15분 동안 한 번만 사용할 수 있습니다. 이 화면을 닫으면 다시 볼 수 없습니다.',
                  ),
                  const SizedBox(height: 12),
                  const Text('회원은 로그인 화면에서 비밀번호 재설정을 누르고 코드를 입력하면 됩니다.'),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('닫기'),
                  ),
                ] else ...[
                  Text(
                    issue
                        ? '회원 본인임을 확인한 후 초기화 코드를 발급해 주세요. 재발급하면 이전 코드는 만료됩니다.'
                        : '관리자에게 초기화 코드를 요청해 주세요. 새 비밀번호는 소속된 모든 교회에 적용되며 모든 기기에서 다시 로그인해야 합니다.',
                  ),
                  const SizedBox(height: 24),
                  field(
                    '이메일 또는 휴대전화',
                    (v) => identifier = v,
                    initial: widget.identifier,
                  ),
                  if (issue) ...[
                    field('회원 이름', (v) => name = v, initial: widget.name),
                    field('관리자 본인 비밀번호', (v) => password = v, secret: true),
                  ] else ...[
                    field('초기화 코드', (v) => code = v),
                    field(
                      '새 비밀번호',
                      (v) => password = v,
                      secret: true,
                      validate: (v) => v.length < 8 || v.length > 128
                          ? '8~128자로 입력해 주세요.'
                          : null,
                    ),
                    field(
                      '새 비밀번호 확인',
                      (_) {},
                      secret: true,
                      validate: (v) =>
                          v != password ? '비밀번호가 일치하지 않습니다.' : null,
                    ),
                  ],
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(
                      busy
                          ? '처리 중…'
                          : issue
                          ? '초기화 코드 발급'
                          : '비밀번호 변경',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
