import 'dart:typed_data';

import '../../../core/network/api_client.dart';

typedef Json = Map<String, dynamic>;

String won(int amount) =>
    "${amount.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')}원";
const statuses = {
  'draft': '임시저장',
  'pending': '결재 대기',
  'approved': '승인',
  'rejected': '반려',
};
const labels = {
  'edit': '수정',
  'submit': '상신',
  'withdraw': '회수',
  'approve': '승인',
  'reject': '반려',
};

class ExpenseRepository {
  ExpenseRepository(this.client);
  final ApiClient client;
  String path(String church) => '/api/v1/churches/$church/expenses';
  Future<List<Json>> list(
    String church,
    bool inbox, {
    int? before,
    bool awaiting = false,
  }) async {
    final cursor = before == null ? '' : '&before=$before';
    return List<Json>.from(
      await client.get(
        '${path(church)}?inbox=$inbox&awaiting=$awaiting$cursor',
      ),
    );
  }

  Future<Json> detail(String church, int id) async =>
      await client.get('${path(church)}/$id');
  Future<List<Json>> categories(String church) async =>
      List<Json>.from(await client.get('${path(church)}/categories'));
  Future<void> category(
    String church,
    int? id,
    String name,
    bool active,
  ) async {
    final url = '${path(church)}/categories';
    final body = {'name': name, 'active': active};
    if (id == null) {
      await client.post(url, body: body);
    } else {
      await client.patch('$url/$id', body: body);
    }
  }

  Future<Json> monthly(String church, DateTime month) async => await client.get(
    '${path(church)}/monthly?year=${month.year}&month=${month.month}',
  );
  String receipts(String church, Json row) =>
      "${path(church)}/${row['id']}/receipts";
  Future<Uint8List> image(String church, Json row, int id) async =>
      Uint8List.fromList(await client.getBytes('${receipts(church, row)}/$id'));
  Future<Json> attach(String church, Json row, Uint8List bytes) async =>
      await client.putMultipart(
        "${receipts(church, row)}?version=${row['version']}",
        bytes: bytes,
        filename: 'receipt.jpg',
      );
  Future<Json> remove(String church, Json row, int id) async => await client
      .delete("${receipts(church, row)}/$id?version=${row['version']}");

  Future<Json> save(String church, Json? original, Json body) async {
    if (original == null) return await client.post(path(church), body: body);
    return await client.patch(
      "${path(church)}/${original['id']}",
      body: {...body, 'version': original['version']},
    );
  }

  Future<Json> decide(
    String church,
    Json row,
    String action,
    String comment,
  ) async => await client.post(
    "${path(church)}/${row['id']}/actions",
    body: {'version': row['version'], 'action': action, 'comment': comment},
  );
}

String expenseError(Object e) {
  if (e is ApiException) {
    if (e.statusCode == 409) return '다른 곳에서 변경된 문서입니다. 목록을 새로고침해 주세요.';
    if (e.statusCode == 403) return '문서 상태와 권한을 확인해 주세요.';
    if (e.statusCode == 422) return '날짜, 금액과 필수 항목을 확인해 주세요.';
  }
  return '처리 결과를 확인하지 못했습니다. 목록을 새로고침해 주세요.';
}
