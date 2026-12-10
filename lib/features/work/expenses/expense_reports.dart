import 'package:flutter/material.dart';

import 'expense_repository.dart';

class ExpenseReport extends StatefulWidget {
  const ExpenseReport({
    super.key,
    required this.repo,
    required this.church,
    required this.manage,
  });
  final ExpenseRepository repo;
  final String church;
  final bool manage;
  @override
  State<ExpenseReport> createState() => _Report();
}

class _Report extends State<ExpenseReport> {
  DateTime month = DateTime.now();
  late Future<Json> report = widget.repo.monthly(widget.church, month);
  late Future<List<Json>> categories = widget.repo.categories(widget.church);
  bool busy = false;
  void move(int delta) => setState(() {
    month = DateTime(month.year, month.month + delta);
    report = widget.repo.monthly(widget.church, month);
  });
  Future<void> edit([Json? item]) async {
    String name = item?['name'] ?? '';
    bool active = item?['active'] ?? true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, change) => AlertDialog(
          scrollable: true,
          title: Text(item == null ? '지출 항목 추가' : '지출 항목 수정'),
          content: Column(
            children: [
              TextFormField(
                initialValue: name,
                maxLength: 60,
                decoration: const InputDecoration(labelText: '항목명'),
                onChanged: (v) => change(() => name = v.trim()),
              ),
              SwitchListTile(
                title: const Text('사용'),
                value: active,
                onChanged: (v) => change(() => active = v),
              ),
              const Text('이미 승인된 문서와 통계에는 기존 이름이 유지됩니다.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: name.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || ok != true) return;
    setState(() => busy = true);
    try {
      await widget.repo.category(widget.church, item?['id'], name, active);
      if (mounted)
        setState(() => categories = widget.repo.categories(widget.church));
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('저장하지 못했습니다. 중복 이름과 권한을 확인해 주세요.')),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('월별 지출 통계')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: '이전 달',
                onPressed: month.year == 1900 && month.month == 1
                    ? null
                    : () => move(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                '${month.year}년 ${month.month}월',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              IconButton(
                tooltip: '다음 달',
                onPressed: month.year == 2100 && month.month == 12
                    ? null
                    : () => move(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          FutureBuilder<Json>(
            future: report,
            builder: (context, s) {
              if (s.connectionState != ConnectionState.done)
                return const LinearProgressIndicator();
              if (s.hasError)
                return TextButton(
                  onPressed: () => move(0),
                  child: const Text('통계 다시 불러오기'),
                );
              final data = s.requireData;
              final amounts = Map<String, int>.from(data['categories']);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "${data['scope'] == 'church' ? '교회 전체' : '내 지출'} · 지출일 기준 승인 ${data['count']}건",
                          ),
                          Text(
                            won(data['total']),
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                  for (final entry in amounts.entries)
                    ListTile(
                      title: Text(entry.key),
                      trailing: Text(won(entry.value)),
                      subtitle: LinearProgressIndicator(
                        value: entry.value / data['total'],
                      ),
                    ),
                ],
              );
            },
          ),
          if (widget.manage) ...[
            const Divider(height: 40),
            ListTile(
              title: const Text('교회 지출 항목 관리'),
              trailing: IconButton(
                tooltip: '항목 추가',
                onPressed: busy ? null : () => edit(),
                icon: const Icon(Icons.add),
              ),
            ),
            FutureBuilder<List<Json>>(
              future: categories,
              builder: (context, s) {
                if (s.hasError)
                  return TextButton(
                    onPressed: () => setState(
                      () => categories = widget.repo.categories(widget.church),
                    ),
                    child: const Text('항목 다시 불러오기'),
                  );
                if (!s.hasData) return const LinearProgressIndicator();
                return Column(
                  children: [
                    for (final c in s.requireData)
                      ListTile(
                        title: Text(c['name']),
                        subtitle: Text(c['active'] ? '사용 중' : '사용 중지'),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: busy ? null : () => edit(c),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    ),
  );
}
