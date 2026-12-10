import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../audio_repository.dart';

class NasPicker extends StatefulWidget {
  const NasPicker({super.key, required this.repo, required this.church});
  final AudioRepository repo;
  final String church;
  @override
  State<NasPicker> createState() => _PickerState();
}

class _PickerState extends State<NasPicker> {
  final history = <({String folder, int offset})>[];
  String folder = '';
  int offset = 0;
  bool saving = false;
  late Future<NasPage> page = load();
  Future<NasPage> load() => widget.repo.browse(widget.church, folder, offset);
  void go(String next, int start, {bool back = false}) {
    if (!back) history.add((folder: folder, offset: offset));
    setState(() {
      folder = next;
      offset = start;
      page = load();
    });
  }

  Future<void> select(String path, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('비공개로 등록할까요?'),
        content: Text('$name\n\n등록 후 수정 화면에서 제목과 공개 여부를 변경할 수 있습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('등록'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => saving = true);
    try {
      await widget.repo.register(widget.church, path, offset);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException && e.statusCode == 409
                ? '이미 등록된 음성입니다.'
                : '등록하지 못했습니다. 폴더를 다시 확인해 주세요.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: history.isEmpty && !saving,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !saving && history.isNotEmpty) {
        final prev = history.removeLast();
        go(prev.folder, prev.offset, back: true);
      }
    },
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => Navigator.maybePop(context)),
        title: const Text('NAS 음성 등록'),
      ),
      body: SafeArea(
        child: FutureBuilder<NasPage>(
          future: page,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done || saving)
              return const Center(child: CircularProgressIndicator());
            if (s.hasError)
              return Center(
                child: TextButton(
                  onPressed: () => setState(() => page = load()),
                  child: const Text(
                    'NAS 연결과 폴더 읽기 권한을 확인해 주세요.\n다시 시도',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            final data = s.requireData;
            return ListView(
              key: ValueKey((folder, offset)),
              children: [
                ListTile(
                  title: Text(folder.isEmpty ? '음성 보관함' : '음성 보관함 / $folder'),
                ),
                if (data.items.isEmpty)
                  const ListTile(title: Text('이 페이지에는 등록 가능한 음성이 없습니다.')),
                for (final row in data.items)
                  ListTile(
                    leading: Icon(
                      row['folder'] ? Icons.folder_outlined : Icons.audiotrack,
                    ),
                    title: Text(row['name']),
                    onTap: () => row['folder']
                        ? go(row['path'], 0)
                        : select(row['path'], row['name']),
                  ),
                if (data.next != null)
                  TextButton(
                    onPressed: () => go(folder, data.next!),
                    child: const Text('다음 페이지'),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
