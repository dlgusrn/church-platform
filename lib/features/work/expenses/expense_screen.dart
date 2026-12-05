import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/permission/app_permission.dart';
import 'expense_repository.dart';
import 'expense_editor.dart';

class ExpenseScreen extends StatelessWidget {
  const ExpenseScreen({super.key, required this.inbox});
  final bool inbox;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final church = state.activeMembership?.church.id;
    final repo = state.expenseRepository;
    if (church == null || repo == null)
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('교회를 선택하고 실제 서버에 연결해 주세요.')),
      );
    if (!state.hasAny(expensePermissions)) {
      return Scaffold(
        appBar: AppBar(title: const Text('전자결재')),
        body: const Center(child: Text('지출결의 문서를 확인하려면 지출결의 권한이 필요합니다.')),
      );
    }
    return ExpenseList(
      key: ValueKey((church, state.currentUser?.id)),
      repo: repo,
      church: church,
      inbox: inbox,
      approver: state.effectivePermissions.contains(
        AppPermission.expenseApprove,
      ),
      create: state.effectivePermissions.contains(AppPermission.expenseCreate),
    );
  }
}

class ExpenseList extends StatefulWidget {
  const ExpenseList({
    super.key,
    required this.repo,
    required this.church,
    required this.inbox,
    required this.create,
    this.approver = false,
  });
  final ExpenseRepository repo;
  final String church;
  final bool inbox, create, approver;
  @override
  State<ExpenseList> createState() => _ListState();
}

class _ListState extends State<ExpenseList> {
  final rows = <Json>[];
  bool busy = false, more = false, awaiting = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool append = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final page = await widget.repo.list(
        widget.church,
        widget.inbox,
        awaiting: awaiting,
        before: append ? rows.last['id'] : null,
      );
      if (!mounted) return;
      if (!append) rows.clear();
      rows.addAll(page);
      more = page.length == 30;
    } catch (e) {
      if (!append) rows.clear();
      error = expenseError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> open([Json? row]) async {
    row ??= await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => ExpenseEditor(repo: widget.repo, church: widget.church),
      ),
    );
    if (!mounted || row == null) return;
    final selected = row;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _Detail(
          repo: widget.repo,
          church: widget.church,
          initial: selected,
        ),
      ),
    );
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.inbox ? '전자결재' : '지출결의'),
      actions: [
        IconButton(
          tooltip: '새로고침',
          onPressed: busy ? null : () => load(),
          icon: const Icon(Icons.refresh),
        ),
        if (!widget.inbox && widget.create)
          TextButton.icon(
            onPressed: busy ? null : () => open(),
            icon: const Icon(Icons.add),
            label: const Text('작성'),
          ),
      ],
    ),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: () => load(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.inbox)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('상신된 지출결의서를 확인합니다.'),
              ),
            if (widget.inbox && widget.approver)
              Align(
                alignment: Alignment.centerLeft,
                child: FilterChip(
                  label: const Text('내 결재 대기'),
                  selected: awaiting,
                  onSelected: busy
                      ? null
                      : (value) {
                          awaiting = value;
                          rows.clear();
                          load();
                        },
                ),
              ),
            if (rows.isEmpty && !busy && error == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('표시할 문서가 없습니다.')),
              ),
            for (final row in rows)
              Card(
                child: ListTile(
                  onTap: busy ? null : () => open(row),
                  title: Text(row['title']),
                  subtitle: Text(
                    "${row['spent_on']} · ${row['author_name']}\n${won(row['total'])}",
                  ),
                  trailing: Text(statuses[row['status']]!),
                ),
              ),
            if (busy)
              const LinearProgressIndicator()
            else if (error != null)
              TextButton(onPressed: () => load(), child: Text('$error 다시 시도'))
            else if (more)
              TextButton(
                onPressed: () => load(append: true),
                child: const Text('더 보기'),
              ),
          ],
        ),
      ),
    ),
  );
}

class _Detail extends StatefulWidget {
  const _Detail({
    required this.repo,
    required this.church,
    required this.initial,
  });
  final ExpenseRepository repo;
  final String church;
  final Json initial;
  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  late Json row = widget.initial;
  bool busy = false;
  Future<void> act(String action) async {
    if (busy) return;
    if (action == 'edit') {
      final result = await Navigator.push<Json>(
        context,
        MaterialPageRoute(
          builder: (_) => ExpenseEditor(
            repo: widget.repo,
            church: widget.church,
            original: row,
          ),
        ),
      );
      if (mounted && result != null) setState(() => row = result);
      return;
    }
    final comment = await showDialog<String>(
      context: context,
      builder: (_) =>
          _Confirm(action: action, title: row['title'], total: row['total']),
    );
    if (!mounted || comment == null) return;
    setState(() => busy = true);
    try {
      final updated = await widget.repo.decide(
        widget.church,
        row,
        action,
        comment,
      );
      if (mounted) setState(() => row = updated);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(expenseError(e))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('지출결의서')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text("#${row['id']}  ·  ${statuses[row['status']]}"),
            const SizedBox(height: 10),
            Text(
              row['title'],
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(
              [
                row['author_name'],
                if (row['department'] != '') row['department'],
                row['spent_on'],
              ].join(' · '),
            ),
            const Divider(height: 36),
            for (final item in row['items'])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item['description']),
                subtitle: Text(won(item['amount'])),
              ),
            Text(
              '합계  ${won(row['total'])}',
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (row['note'] != '') Text(row['note']),
            const Divider(height: 36),
            if ((row['history'] as List).isNotEmpty)
              Text('결재 이력', style: Theme.of(context).textTheme.titleMedium),
            for (final event in row['history'])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text("${labels[event['action']]} · ${event['actor']}"),
                subtitle: Text(
                  [
                    DateTime.parse(event['at'])
                        .toLocal()
                        .toString()
                        .substring(0, 16),
                    won(event['total']),
                    if (event['comment'] != '') event['comment'],
                  ].join(' · '),
                ),
              ),
            for (final action in row['actions'])
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: FilledButton(
                  onPressed: busy ? null : () => act(action),
                  child: Text(labels[action]!),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _Confirm extends StatefulWidget {
  const _Confirm({
    required this.action,
    required this.title,
    required this.total,
  });
  final String action, title;
  final int total;
  @override
  State<_Confirm> createState() => _ConfirmState();
}

class _ConfirmState extends State<_Confirm> {
  String comment = '';
  @override
  Widget build(BuildContext context) {
    final reject = widget.action == 'reject';
    final label = labels[widget.action]!;
    return AlertDialog(
      scrollable: true,
      title: Text('$label 처리할까요?'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title),
          Text(won(widget.total)),
          const SizedBox(height: 16),
          TextField(
            maxLength: 500,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: reject ? '반려 사유 (필수)' : '의견 (선택)',
              alignLabelWithHint: true,
            ),
            onChanged: (v) => setState(() => comment = v.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: reject && comment.isEmpty
              ? null
              : () => Navigator.pop(context, comment),
          child: Text(label),
        ),
      ],
    );
  }
}
