class Church {
  const Church({required this.id, required this.name, this.code = ''});
  final String id;
  final String name;
  final String code;
}

class ChurchProfile {
  const ChurchProfile({
    required this.name,
    this.pastor,
    this.phone,
    this.address,
    this.introduction,
  });
  final String name;
  final String? pastor, phone, address, introduction;

  Map<String, dynamic> toJson() => {
    'name': name,
    'pastor': pastor,
    'phone': phone,
    'address': address,
    'introduction': introduction,
  };
}

class ChurchDetail {
  const ChurchDetail({
    required this.church,
    required this.profile,
    required this.canCreate,
    required this.canEdit,
  });
  final Church church;
  final ChurchProfile profile;
  final bool canCreate, canEdit;
}
