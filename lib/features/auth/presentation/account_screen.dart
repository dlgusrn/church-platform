import 'package:flutter/material.dart';

import '../../../core/auth/auth_repository.dart';
import '../../../core/network/api_client.dart';
import '../../../shared/models/user.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.user,
    required this.repository,
    required this.password,
    required this.onProfile,
    required this.onPasswordChanged,
  });
  final AppUser user;
  final AccountRepository repository;
  final bool password;
  final ValueChanged<AppUser> onProfile;
  final Future<void> Function() onPasswordChanged;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.user.name);
  late final email = TextEditingController(text: widget.user.email);
  late final phone = TextEditingController(text: widget.user.phone);
  final current = TextEditingController();
  final next = TextEditingController();
  final confirm = TextEditingController();
  final visible = <TextEditingController>{};
  bool busy = false;
  String? error;

  @override
  void dispose() {
    for (final field in [name, email, phone, current, next, confirm]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (widget.password) {
        await widget.repository.changePassword(current.text, next.text);
      } else {
        final user = await widget.repository.updateProfile(
          name: name.text.trim(),
          email: email.text.trim().isEmpty ? null : email.text.trim(),
          phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
          currentPassword: current.text,
        );
        widget.onProfile(user);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e is ApiException ? e.message : '저장하지 못했습니다. 연결 상태를 확인해 주세요.';
      });
      return;
    }
    if (!mounted) return;
    if (widget.password) {
      final signOut = widget.onPasswordChanged;
      Navigator.of(context).popUntil((route) => route.isFirst);
      await signOut();
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('회원 정보를 저장했습니다.')));
      Navigator.of(context).pop();
    }
  }

  Widget secret(
    String label,
    TextEditingController field,
    String? Function(String) validate,
  ) {
    final show = visible.contains(field);
    return TextFormField(
      controller: field,
      enabled: !busy,
      obscureText: !show,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: [
        field == current ? AutofillHints.password : AutofillHints.newPassword,
      ],
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: IconButton(
          tooltip: show ? '비밀번호 숨기기' : '비밀번호 보기',
          icon: Icon(
            show ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          ),
          onPressed: () => setState(() {
            if (show) {
              visible.remove(field);
            } else {
              visible.add(field);
            }
          }),
        ),
      ),
      validator: (value) => validate(value ?? ''),
    );
  }

  @override
  Widget build(BuildContext context) {
    final password = widget.password;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(password ? '비밀번호 변경' : '내 정보 수정'),
          actions: [
            if (!password)
              TextButton(
                onPressed: busy
                    ? null
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => AccountScreen(
                            user: widget.user,
                            repository: widget.repository,
                            password: true,
                            onProfile: widget.onProfile,
                            onPasswordChanged: widget.onPasswordChanged,
                          ),
                        ),
                      ),
                child: const Text('비밀번호 변경'),
              ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: AutofillGroup(
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      password ? '변경 후 모든 기기에서 다시 로그인해야 합니다.' : '모든 소속 교회에 동일하게 적용됩니다. 로그인에 사용할 이메일 또는 휴대전화 번호를 하나 이상 남겨 주세요.',
                    ),
                    if (!password) ...[
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: name,
                        enabled: !busy,
                        maxLength: 100,
                        decoration: const InputDecoration(labelText: '이름'),
                        validator: (v) =>
                            name.text.trim().isEmpty ? '이름을 입력해 주세요.' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: email,
                        enabled: !busy,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        decoration: const InputDecoration(labelText: '이메일'),
                        validator: (v) {
                          final value = email.text.trim();
                          if (value.isEmpty && phone.text.trim().isEmpty)
                            return '이메일 또는 휴대전화 번호가 필요합니다.';
                          if (value.isNotEmpty &&
                              !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                  .hasMatch(value))
                            return '이메일 형식을 확인해 주세요.';
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: phone,
                        enabled: !busy,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(labelText: '휴대전화'),
                        validator: (v) {
                          final value = phone.text.trim();
                          if (value.isEmpty) return null;
                          if (value.length > 32 ||
                              !RegExp(r'^[+0-9 ()-]+$').hasMatch(value) ||
                              value.replaceAll(RegExp(r'\D'), '').length < 8)
                            return '휴대전화 번호를 확인해 주세요.';
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 20),
                    secret(
                      '현재 비밀번호',
                      current,
                      (v) => v.isEmpty ? '현재 비밀번호를 입력해 주세요.' : null,
                    ),
                    if (password) ...[
                      const SizedBox(height: 12),
                      secret('새 비밀번호', next, (v) {
                        if (v.trim().isEmpty ||
                            v.runes.length < 8 ||
                            v.runes.length > 128)
                          return '8~128자로 입력해 주세요.';
                        return v == current.text
                            ? '현재와 다른 비밀번호를 입력해 주세요.'
                            : null;
                      }),
                      const SizedBox(height: 12),
                      secret(
                        '새 비밀번호 확인',
                        confirm,
                        (v) => v != next.text ? '새 비밀번호가 일치하지 않습니다.' : null,
                      ),
                    ],
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: busy ? null : save,
                      child: Text(
                        busy
                            ? '저장 중'
                            : password
                            ? '변경 후 다시 로그인'
                            : '저장',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
