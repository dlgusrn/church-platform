import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'expense_repository.dart';

class _Line {
  _Line([Json? item])
    : category = item?['category_id'],
      name = TextEditingController(text: item?['description']),
      amount = TextEditingController(text: item?['amount']?.toString());
  int? category;
  final TextEditingController name, amount;
  int get value => int.tryParse(amount.text) ?? 0;
  void dispose() {
    name.dispose();
    amount.dispose();
  }
}

class ExpenseEditor extends StatefulWidget {
  const ExpenseEditor({
    super.key,
    required this.repo,
    required this.church,
    this.original,
  });
  final ExpenseRepository repo;
  final String church;
  final Json? original;
  @override
  State<ExpenseEditor> createState() => _Editor();
}

class _Editor extends State<ExpenseEditor> {
  final form = GlobalKey<FormState>();
  late final title = TextEditingController(text: widget.original?['title']);
  late final department = TextEditingController(
    text: widget.original?['department'],
  );
  late final note = TextEditingController(text: widget.original?['note']);
  late DateTime date =
      DateTime.tryParse(widget.original?['spent_on'] ?? '') ?? DateTime.now();
  late final lines = <_Line>[
    if (widget.original == null)
      _Line()
    else
      for (final item in widget.original!['items']) _Line(item),
  ];
  late Future<List<Json>> categories = widget.repo.categories(widget.church);
  bool busy = false;
  String get day => date.toIso8601String().split('T').first;
  @override
  void dispose() {
    title.dispose();
    department.dispose();
    note.dispose();
    for (final line in lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final result = await widget.repo.save(widget.church, widget.original, {
        'title': title.text.trim(),
        'department': department.text.trim(),
        'spent_on': day,
        'note': note.text.trim(),
        'items': [
          for (final line in lines)
            {
              'category_id': line.category,
              'description': line.name.text.trim(),
              'amount': line.value,
            },
        ],
      });
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(expenseError(e))));
    }
  }

  String? requiredText(String? value) =>
      value!.trim().isEmpty ? '내용을 입력해 주세요.' : null;
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.original == null ? '지출결의서 작성' : '지출결의서 수정'),
      ),
      body: SafeArea(
        child: Form(
          key: form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: title,
                  maxLength: 150,
                  decoration: const InputDecoration(labelText: '제목'),
                  validator: requiredText,
                ),
                TextFormField(
                  controller: department,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: '부서 (선택)'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('지출일'),
                  subtitle: Text(day),
                  trailing: const Icon(Icons.calendar_month_outlined),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(1900),
                      lastDate: DateTime(2100, 12, 31),
                    );
                    if (picked != null && mounted)
                      setState(() => date = picked);
                  },
                ),
                const Divider(),
                Text('지출 내역', style: Theme.of(context).textTheme.titleMedium),
                for (final line in lines)
                  Padding(
                    key: ObjectKey(line),
                    padding: const EdgeInsets.only(top: 16),
                    child: Column(
                      children: [
                        FutureBuilder<List<Json>>(
                          future: categories,
                          builder: (context, s) {
                            if (s.hasError)
                              return TextButton(
                                onPressed: () => setState(
                                  () => categories = widget.repo.categories(
                                    widget.church,
                                  ),
                                ),
                                child: const Text('지출 항목 다시 불러오기'),
                              );
                            if (!s.hasData)
                              return const LinearProgressIndicator();
                            final options = s.requireData.where(
                              (c) =>
                                  c['active'] == true ||
                                  c['id'] == line.category,
                            );
                            return DropdownButtonFormField<int>(
                              initialValue: line.category ?? 0,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: '지출 항목',
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: 0,
                                  child: Text('미분류'),
                                ),
                                for (final c in options)
                                  DropdownMenuItem<int>(
                                    value: c['id'],
                                    child: Text(
                                      c['name'],
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (v) =>
                                  line.category = v == 0 ? null : v,
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: line.name,
                          maxLength: 150,
                          decoration: const InputDecoration(labelText: '사용 내역'),
                          validator: requiredText,
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: line.amount,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(12),
                                ],
                                decoration: const InputDecoration(
                                  labelText: '금액',
                                  suffixText: '원',
                                ),
                                validator: (_) =>
                                    line.value < 1 ? '1원 이상 입력해 주세요.' : null,
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            if (lines.length > 1)
                              IconButton(
                                tooltip: '항목 삭제',
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: () {
                                  setState(() => lines.remove(line));
                                  WidgetsBinding.instance.addPostFrameCallback(
                                    (_) => line.dispose(),
                                  );
                                },
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                TextButton.icon(
                  onPressed: lines.length >= 100
                      ? null
                      : () => setState(() => lines.add(_Line())),
                  icon: const Icon(Icons.add),
                  label: const Text('항목 추가'),
                ),
                Text(
                  '합계  ${won(lines.fold<int>(0, (sum, l) => sum + l.value))}',
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: note,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: '비고 (선택)',
                    alignLabelWithHint: true,
                  ),
                ),
                FilledButton(
                  onPressed: busy ? null : save,
                  child: Text(
                    busy
                        ? '저장 중…'
                        : widget.original == null
                        ? '임시저장'
                        : '저장',
                  ),
                ),
                const Text(
                  '저장 후 상세 화면에서 영수증을 첨부하고 상신할 수 있습니다.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
