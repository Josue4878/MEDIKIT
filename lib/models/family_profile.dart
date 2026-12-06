class FamilyProfile {
  final String id, name;
  final int color;
  const FamilyProfile({required this.id, required this.name, required this.color});
  static const personalId = 'personal';
  static const colors = <int>[0xFF087C70, 0xFF536DB5, 0xFFB85D78, 0xFF96631F, 0xFF7858A8, 0xFF3E8298, 0xFFAC5644, 0xFF587340];
  static const personal = FamilyProfile(id: personalId, name: '', color: 0xFF087C70);
  factory FamilyProfile.fromJson(Map<String,dynamic> j) => FamilyProfile(id: j['id'] as String, name: j['name'] as String, color: j['color'] as int);
  Map<String,dynamic> toJson() => {'id': id, 'name': name, 'color': color};
}
