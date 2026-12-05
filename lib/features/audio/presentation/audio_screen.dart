import 'nas_picker.dart';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/permission/app_permission.dart';
import '../audio_repository.dart';
import 'audio_player.dart';

class AudioScreen extends StatelessWidget {
  const AudioScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final church = state.activeMembership?.church.id;
    final repo = state.audioRepository;
    final permissions = state.effectivePermissions;
    final manage = permissions.contains(AppPermission.mediaAudioManage);
    if (church == null ||
        (!manage && !permissions.contains(AppPermission.mediaAudioView)))
      return const SizedBox.shrink();
    if (repo == null)
      return const Center(child: Text('실제 서버 연결 모드에서 이용할 수 있습니다.'));
    return AudioLibrary(
      key: ValueKey((church, manage, state.currentUser?.id)),
      repo: repo,
      church: church,
      manage: manage,
      canBrowse: state.currentUser?.isPlatformAdmin == true,
    );
  }
}

class AudioLibrary extends StatefulWidget {
  const AudioLibrary({
    super.key,
    required this.repo,
    required this.church,
    required this.manage,
    this.canBrowse = false,
  });
  final AudioRepository repo;
  final String church;
  final bool manage, canBrowse;
  @override
  State<AudioLibrary> createState() => _LibraryState();
}

class _LibraryState extends State<AudioLibrary> {
  late Future<List<AudioItem>> items = load();
  AudioItem? playing;
  Future<List<AudioItem>> load() =>
      widget.repo.list(widget.church, widget.manage);
  Future<void> refresh() async {
    if (!mounted) return;
    setState(() {
      playing = null;
      items = load();
    });
    try {
      await items;
    } catch (_) {
      /* FutureBuilder displays the retry action. */
    }
  }

  Future<void> edit([AudioItem? item]) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _Editor(repo: widget.repo, church: widget.church, item: item),
      ),
    );
    if (changed == true) await refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('음성'),
      actions: [
        if (widget.manage && widget.canBrowse)
          TextButton.icon(
            icon: const Icon(Icons.folder_open),
            label: const Text('NAS 등록'),
            onPressed: () async {
              final changed = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      NasPicker(repo: widget.repo, church: widget.church),
                ),
              );
              if (changed == true) await refresh();
            },
          ),
        if (widget.manage)
          TextButton.icon(
            onPressed: () => edit(),
            icon: const Icon(Icons.add),
            label: const Text('등록'),
          ),
      ],
    ),
    bottomNavigationBar: playing == null
        ? null
        : Material(
            elevation: 4,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    playing!.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  AudioPlayer(
                    key: ValueKey(playing!.id),
                    source: () => widget.repo.source(
                      widget.church,
                      playing!,
                      widget.manage,
                    ),
                  ),
                ],
              ),
            ),
          ),
    body: FutureBuilder<List<AudioItem>>(
      future: items,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError)
          return Center(
            child: TextButton(
              onPressed: refresh,
              child: const Text('음성을 불러오지 못했습니다. 다시 시도'),
            ),
          );
        final rows = snapshot.requireData;
        return RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('등록된 음성이 없습니다.')),
                ),
              for (final item in rows)
                Column(
                  key: ValueKey(item.id),
                  children: [
                    ListTile(
                      leading: Icon(
                        playing?.id == item.id
                            ? Icons.stop_circle_outlined
                            : Icons.play_circle_outline,
                      ),
                      title: Text(item.title),
                      subtitle: Text(
                        [
                          if (item.speaker.isNotEmpty) item.speaker,
                          if (widget.manage) item.published ? '공개' : '비공개',
                        ].join(' · '),
                      ),
                      onTap: () => setState(
                        () => playing = playing?.id == item.id ? null : item,
                      ),
                      trailing: widget.manage
                          ? IconButton(
                              tooltip: '수정',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => edit(item),
                            )
                          : null,
                    ),
                    const Divider(),
                  ],
                ),
            ],
          ),
        );
      },
    ),
  );
}

class _Editor extends StatefulWidget {
  const _Editor({required this.repo, required this.church, this.item});
  final AudioRepository repo;
  final String church;
  final AudioItem? item;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final form = GlobalKey<FormState>();
  late String title = widget.item?.title ?? '',
      speaker = widget.item?.speaker ?? '',
      url = widget.item?.url ?? '';
  late bool published = widget.item?.published ?? false;
  bool busy = false;
  Future<void> submit(bool remove) async {
    if (busy) return;
    if (remove) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('음성 목록에서 삭제할까요?'),
          content: const Text('원본 파일은 유지됩니다.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('삭제'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    } else {
      if (!form.currentState!.validate()) return;
      form.currentState!.save();
    }
    setState(() => busy = true);
    try {
      if (remove) {
        await widget.repo.remove(widget.church, widget.item!.id);
      } else {
        await widget.repo.save(
          widget.church,
          AudioItem(widget.item?.id ?? 0, title, speaker, url, published),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('처리하지 못했습니다. 권한과 입력 내용을 확인해 주세요.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: Text(widget.item == null ? '음성 등록' : '음성 수정')),
      body: SafeArea(
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextFormField(
                initialValue: title,
                maxLength: 150,
                decoration: const InputDecoration(labelText: '제목'),
                validator: (v) => v!.trim().isEmpty ? '제목을 입력해 주세요.' : null,
                onSaved: (v) => title = v!.trim(),
              ),
              TextFormField(
                initialValue: speaker,
                maxLength: 100,
                decoration: const InputDecoration(labelText: '설교자 또는 진행자 (선택)'),
                onSaved: (v) => speaker = v!.trim(),
              ),
              if (widget.item?.url == '')
                const ListTile(
                  leading: Icon(Icons.folder_outlined),
                  title: Text('NAS 음성 파일'),
                )
              else
                TextFormField(
                  initialValue: url,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  maxLength: 2048,
                  decoration: const InputDecoration(
                    labelText: '음성 파일 주소',
                    hintText: 'https://example.org/message.mp3',
                    helperText: '로그인 없이 재생되는 HTTPS 링크를 입력해 주세요.',
                  ),
                  validator: (v) => validAudioLink(v!.trim())
                      ? null
                      : 'HTTPS 음성 파일 주소를 확인해 주세요.',
                  onSaved: (v) => url = v!.trim(),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('교회에 공개'),
                subtitle: const Text('음성 조회 권한이 있는 회원에게 표시됩니다.'),
                value: published,
                onChanged: (v) => setState(() => published = v),
              ),
              FilledButton(
                onPressed: busy ? null : () => submit(false),
                child: Text(busy ? '처리 중…' : '저장'),
              ),
              if (widget.item != null)
                TextButton(
                  onPressed: busy ? null : () => submit(true),
                  child: const Text('삭제'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

bool validAudioLink(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !value.contains(RegExp(r'[\s\\]'));
}
