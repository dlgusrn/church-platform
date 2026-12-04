import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/permission/app_permission.dart';
import '../models/notice_audience.dart';
import '../models/church.dart';

class NoticeAudienceEditor extends StatelessWidget {
  const NoticeAudienceEditor({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final NoticeAudience? value;
  final ValueChanged<NoticeAudience>? onChanged;

  @override
  Widget build(BuildContext context) {
    final state = context
        .dependOnInheritedWidgetOfExactType<AppScope>()
        ?.notifier;
    final church = state?.activeMembership?.church;
    if (state == null ||
        church == null ||
        !state.has(AppPermission.churchManage)) {
      return const SizedBox.shrink();
    }
    return NoticeAudienceField(
      selected: value?.churchIds ?? {church.id},
      onChanged: onChanged == null
          ? null
          : (ids) => onChanged!(NoticeAudience(ids)),
    );
  }
}

/// An empty selection means all churches, including churches added later.
class NoticeAudienceField extends StatelessWidget {
  const NoticeAudienceField({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final Set<String> selected;
  final ValueChanged<Set<String>>? onChanged;

  Future<void> _choose(BuildContext context) async {
    final repository = AppScope.of(context).churchRepository;
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (_) =>
          _ChurchPicker(load: repository.getChurches, initial: selected),
    );
    if (context.mounted && result != null) onChanged?.call(result);
  }

  @override
  Widget build(BuildContext context) {
    final church = AppScope.of(context).activeMembership?.church;
    final label = selected.isEmpty
        ? '전체 교회 · 이후 추가되는 교회 포함'
        : selected.length == 1 && selected.first == church?.id
        ? church!.name
        : '선택한 교회 ${selected.length}곳';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('노출 대상'),
      subtitle: Text(label),
      trailing: const Icon(Icons.expand_more),
      onTap: onChanged == null ? null : () => _choose(context),
    );
  }
}

class _ChurchPicker extends StatefulWidget {
  const _ChurchPicker({required this.load, required this.initial});
  final Future<List<Church>> Function() load;
  final Set<String> initial;

  @override
  State<_ChurchPicker> createState() => _ChurchPickerState();
}

class _ChurchPickerState extends State<_ChurchPicker> {
  late Future<List<Church>> churches = widget.load();
  late final selected = {...widget.initial};
  late bool all = selected.isEmpty;
  String query = '';

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Church>>(
    future: churches,
    builder: (context, snapshot) {
      final items = snapshot.data ?? const <Church>[];
      final filtered = items.where((c) => c.name.contains(query)).toList();
      final valid =
          all ||
          (selected.isNotEmpty &&
              items.map((c) => c.id).toSet().containsAll(selected));
      return AlertDialog(
        title: const Text('노출 대상 선택'),
        content: SizedBox(
          width: 420,
          height: 360,
          child: snapshot.hasError
              ? Center(
                  child: TextButton(
                    onPressed: () {
                      final next = widget.load();
                      setState(() {
                        churches = next;
                      });
                    },
                    child: const Text('교회 목록 다시 불러오기'),
                  ),
                )
              : !snapshot.hasData
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    CheckboxListTile(
                      title: const Text('전체 교회'),
                      subtitle: const Text('앞으로 추가되는 교회도 포함합니다.'),
                      value: all,
                      onChanged: (value) => setState(() {
                        all = value == true;
                        selected.clear();
                      }),
                    ),
                    TextField(
                      decoration: const InputDecoration(
                        hintText: '교회 이름 검색',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (value) =>
                          setState(() => query = value.trim()),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (_, index) {
                          final church = filtered[index];
                          return CheckboxListTile(
                            title: Text(church.name),
                            value: !all && selected.contains(church.id),
                            onChanged: (value) => setState(() {
                              all = false;
                              if (value == true) {
                                selected.add(church.id);
                              } else {
                                selected.remove(church.id);
                              }
                            }),
                          );
                        },
                      ),
                    ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: snapshot.hasData && valid
                ? () => Navigator.pop(context, all ? <String>{} : selected)
                : null,
            child: const Text('적용'),
          ),
        ],
      );
    },
  );
}
