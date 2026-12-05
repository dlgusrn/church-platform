import 'dart:convert';

import 'package:flutter/services.dart';

import 'expense_repository.dart';

String expenseHtml(Json row, List<String> images) {
  String esc(Object? value) =>
      const HtmlEscape().convert(value?.toString() ?? '');
  final lines = StringBuffer(), history = StringBuffer();
  for (final item in row['items']) {
    lines.write(
      '<tr><td>${esc(item['category'] ?? '')}</td><td>${esc(item['description'])}</td><td class="amount">${won(item['amount'])}</td></tr>',
    );
  }
  for (final event in row['history']) {
    final time = DateTime.parse(event['at'])
        .toLocal()
        .toString()
        .substring(0, 16);
    history.write(
      '<tr><td>$time</td><td>${labels[event['action']]} · ${esc(event['actor'])}</td><td>${esc(event['comment'])}</td></tr>',
    );
  }
  return '''<!doctype html><html lang="ko"><meta charset="utf-8"><style>
 @page {size:A4;margin:16mm}body{font:14px sans-serif;color:#172822;overflow-wrap:anywhere}
 h1{text-align:center;letter-spacing:4px}h2{font-size:17px;margin-top:24px}
 table{width:100%;border-collapse:collapse;table-layout:fixed}td,th{border:1px solid #adb9b5;padding:9px;white-space:pre-wrap;word-break:break-all}
 th{background:#edf4f1}tr{break-inside:avoid}.amount{text-align:right}p{white-space:pre-wrap}
 section{page-break-before:always;text-align:center}img{max-width:100%;max-height:225mm}
 </style><body><h1>지출결의서</h1><p>${esc(row['church_name'])} · #${row['id']} · ${statuses[row['status']]}</p>
 <h2>${esc(row['title'])}</h2><table><tr><th>작성자</th><td>${esc(row['author_name'])}</td><th>지출일</th><td>${esc(row['spent_on'])}</td></tr>
 <tr><th>부서</th><td colspan="3">${esc(row['department'])}</td></tr></table>
 <h2>지출 내역</h2><table><tr><th>항목</th><th>사용 내역</th><th>금액</th></tr>$lines
 <tr><th colspan="2">합계</th><td class="amount">${won(row['total'])}</td></tr></table>
 <p>${esc(row['note'])}</p><h2>결재 이력</h2><table><tr><th>처리 일시</th><th>처리자</th><th>의견</th></tr>$history</table>
 ${[for (int i = 0; i < images.length; i++) '<section><h2>영수증 ${i + 1}</h2><img src="data:image/jpeg;base64,${images[i]}"></section>'].join()}
 </body></html>''';
}

Future<void> printExpense(
  ExpenseRepository repo,
  String church,
  Json row,
) async {
  final current = await repo.detail(church, row['id']);
  if (current['version'] != row['version']) throw StateError('stale');
  final images = <String>[];
  for (final id in current['receipts']) {
    images.add(base64Encode(await repo.image(church, current, id)));
  }
  await const MethodChannel('church_app/expense_print')
      .invokeMethod<void>('print', expenseHtml(current, images));
}
