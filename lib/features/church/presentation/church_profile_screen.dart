import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../shared/models/church.dart';
import '../data/church_repository.dart';

class ChurchProfileScreen extends StatefulWidget {
  const ChurchProfileScreen({
    super.key,
    required this.churchId,
    required this.repository,
    required this.onSaved,
  });
  final String churchId;
  final ManagedChurchRepository repository;
  final Future<void> Function() onSaved;

  @override
  State<ChurchProfileScreen> createState() => _ChurchProfileScreenState();
}

class _ChurchProfileScreenState extends State<ChurchProfileScreen> {
  late Future<ChurchDetail> detail = widget.repository.detail(widget.churchId);

  void reload() {
    setState(() {
      detail = widget.repository.detail(widget.churchId);
    });
  }

  Future<void> edit(ChurchProfile? initial) async {
    final saved = await editChurchProfile(
      context,
      widget.repository,
      widget.churchId,
      widget.onSaved,
      initial: initial,
    );
    if (mounted && saved) reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('교회 정보')),
    body: FutureBuilder<ChurchDetail>(
      future: detail,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return Center(
            child: TextButton(
              onPressed: reload,
              child: const Text('교회 정보 다시 불러오기'),
            ),
          );
        final data = snapshot.data;
        if (data == null)
          return const Center(child: CircularProgressIndicator());
        final info = data.profile;
        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(info.name, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 16),
              for (final entry in {
                '담임목사': info.pastor,
                '대표 전화': info.phone,
                '주소': info.address,
                '교회 소개': info.introduction,
              }.entries)
                if (entry.value != null || data.canEdit)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(entry.key),
                    subtitle: SelectableText(entry.value ?? '미등록'),
                  ),
              if (!data.canEdit &&
                  [
                    info.pastor,
                    info.phone,
                    info.address,
                    info.introduction,
                  ].every((v) => v == null))
                const Text('등록된 교회 소개가 없습니다.'),
              const SizedBox(height: 20),
              if (data.canEdit)
                FilledButton(
                  onPressed: () => edit(info),
                  child: const Text('교회 정보 수정'),
                ),
              if (data.canCreate) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => edit(null),
                  icon: const Icon(Icons.add),
                  label: const Text('새 교회 등록'),
                ),
              ],
            ],
          ),
        );
      },
    ),
  );
}

Future<bool> editChurchProfile(
  BuildContext context,
  ManagedChurchRepository repository,
  String churchId,
  Future<void> Function() onSaved, {
  ChurchProfile? initial,
}) async {
  final result = await Navigator.push<Church>(
    context,
    MaterialPageRoute(
      builder: (_) => _Editor(
        initial: initial,
        save: (profile) =>
            repository.save(churchId, profile, create: initial == null),
      ),
    ),
  );
  if (result == null) return false;
  var message = initial == null
      ? '${result.name} 등록이 완료되었습니다.'
      : '교회 정보를 저장했습니다.';
  try {
    await onSaved();
  } catch (_) {
    message = '저장했습니다. 최신 목록을 보려면 새로고침해 주세요.';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
  return true;
}

class _Editor extends StatefulWidget {
  const _Editor({required this.initial, required this.save});
  final ChurchProfile? initial;
  final Future<Church> Function(ChurchProfile) save;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final form = GlobalKey<FormState>();
  final values = <String, String?>{};
  bool busy = false;
  String? error;

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    form.currentState!.save();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.save(
        ChurchProfile(
          name: values['교회명']!,
          pastor: values['담임목사'],
          phone: values['대표 전화'],
          address: values['주소'],
          introduction: values['교회 소개'],
        ),
      );
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          error = e is ApiException ? e.message : '저장하지 못했습니다. 다시 시도해 주세요.';
        });
    }
  }

  Widget field(
    String label,
    String? initial,
    int limit, {
    bool required = false,
    bool phone = false,
    bool multiline = false,
  }) => TextFormField(
    enabled: !busy,
    initialValue: initial,
    maxLength: limit,
    minLines: multiline ? 4 : 1,
    maxLines: multiline ? 8 : 1,
    keyboardType: phone ? TextInputType.phone : null,
    decoration: InputDecoration(
      labelText: required ? '$label (필수)' : label,
      alignLabelWithHint: true,
    ),
    validator: (text) {
      final value = text?.trim() ?? '';
      if (required && value.isEmpty) return '교회명을 입력해 주세요.';
      if (phone &&
          value.isNotEmpty &&
          (!RegExp(r'^[0-9+(). -]+$').hasMatch(value) ||
              !RegExp(r'[0-9]').hasMatch(value)))
        return '전화번호를 확인해 주세요.';
      return null;
    },
    onSaved: (text) {
      final value = text?.trim() ?? '';
      values[label] = value.isEmpty ? null : value;
    },
  );

  @override
  Widget build(BuildContext context) {
    final info = widget.initial;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: Text(info == null ? '새 교회 등록' : '교회 정보 수정')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (info == null)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 18),
                      child: Text(
                        '등록 후 전체 교회 목록에서 새 교회를 선택할 수 있습니다. 현재 교회는 유지됩니다.',
                      ),
                    ),
                  field('교회명', info?.name, 150, required: true),
                  field('담임목사', info?.pastor, 100),
                  field('대표 전화', info?.phone, 32, phone: true),
                  field('주소', info?.address, 255),
                  field('교회 소개', info?.introduction, 2000, multiline: true),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(
                      busy
                          ? '저장 중'
                          : info == null
                          ? '등록'
                          : '저장',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
