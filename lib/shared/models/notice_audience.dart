class NoticeAudience {
  const NoticeAudience(this.churchIds);

  // Only an explicit "all churches" selection is represented by an empty set.
  final Set<String> churchIds;

  bool isLocal(String owner) =>
      churchIds.length == 1 && churchIds.contains(owner);
  String label(String owner) => churchIds.isEmpty
      ? '전체 교회'
      : isLocal(owner)
      ? '현재 교회'
      : '선택한 교회 ${churchIds.length}곳';

  static NoticeAudience? parse(dynamic json) => json == null
      ? null
      : NoticeAudience.fromJson(json as Map<String, dynamic>);

  factory NoticeAudience.fromJson(Map<String, dynamic> json) {
    if (json['all_churches'] == true) return const NoticeAudience({});
    final ids = (json['church_ids'] as List).map((id) => id.toString()).toSet();
    if (ids.isEmpty) throw const FormatException('공지 대상 교회가 없습니다.');
    return NoticeAudience(ids);
  }

  Map<String, dynamic> toJson() => {
    'all_churches': churchIds.isEmpty,
    'church_ids': churchIds.map(int.parse).toList(),
  };
}
