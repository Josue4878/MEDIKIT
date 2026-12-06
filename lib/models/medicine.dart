class Medicine {
  final String id;
  final String profileId;
  final String name;
  final String strength;
  final String form;
  final int quantity;
  final int minimumStock;
  final String batch;
  final String expiry;
  final String notes;
  final DateTime createdAt;

  const Medicine({
    required this.id,
    this.profileId = 'personal',
    required this.name,
    this.strength = '',
    this.form = '',
    this.quantity = 1,
    this.minimumStock = 5,
    this.batch = '',
    this.expiry = '',
    this.notes = '',
    required this.createdAt,
  });

  Medicine copyWith({
    String? name, String? strength, String? form, int? quantity,
    int? minimumStock, String? batch, String? expiry, String? notes,
  }) => Medicine(
    id: id,
    profileId: profileId,
    name: name ?? this.name,
    strength: strength ?? this.strength,
    form: form ?? this.form,
    quantity: quantity ?? this.quantity,
    minimumStock: minimumStock ?? this.minimumStock,
    batch: batch ?? this.batch,
    expiry: expiry ?? this.expiry,
    notes: notes ?? this.notes,
    createdAt: createdAt,
  );

  DateTime? get expiryDate {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(expiry)) return null;
    final date = DateTime.tryParse(expiry);
    if (date == null || formatDate(date) != expiry) return null;
    return date;
  }

  int? get daysToExpiry {
    final date = expiryDate;
    if (date == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return date.difference(today).inDays;
  }

  bool get lowStock => quantity <= minimumStock;
  bool get expired => daysToExpiry != null && daysToExpiry! < 0;
  bool get nearExpiry => daysToExpiry != null && daysToExpiry! >= 0 && daysToExpiry! <= 30;

  Map<String, dynamic> toJson() => {
    'id': id, 'profileId': profileId, 'name': name, 'strength': strength, 'form': form,
    'quantity': quantity, 'minimumStock': minimumStock, 'batch': batch,
    'expiry': expiry, 'notes': notes, 'createdAt': createdAt.toIso8601String(),
  };

  factory Medicine.fromJson(Map<String, dynamic> json) => Medicine(
    id: '${json['id'] ?? ''}',
    profileId: '${json['profileId'] ?? 'personal'}',
    name: '${json['name'] ?? ''}',
    strength: '${json['strength'] ?? ''}',
    form: '${json['form'] ?? ''}',
    quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    minimumStock: (json['minimumStock'] as num?)?.toInt() ?? 5,
    batch: '${json['batch'] ?? ''}',
    expiry: '${json['expiry'] ?? ''}',
    notes: '${json['notes'] ?? ''}',
    createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}') ?? DateTime.now(),
  );
}

String formatDate(DateTime date) =>
  '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

class MedicineSchedule {
  final String id;
  final String medicineId;
  final int hour;
  final int minute;
  final String notes;
  final String dose;
  final String mealTiming;
  final List<int> weekdays;
  final String startDate;
  final String endDate;

  const MedicineSchedule({
    required this.id,
    required this.medicineId,
    required this.hour,
    required this.minute,
    this.notes = '',
    this.dose = '',
    this.mealTiming = '',
    this.weekdays = const [1, 2, 3, 4, 5, 6, 7],
    this.startDate = '',
    this.endDate = '',
  });

  String get timeLabel =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  String get daysLabel {
    if (weekdays.length == 7) return 'Todos los días';
    const symbols = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
    final selected = weekdays.where((d) => d >= 1 && d <= 7).toList()..sort();
    return selected.map((d) => symbols[d - 1]).join(', ');
  }

  bool activeOn(DateTime date) {
    if (!weekdays.contains(date.weekday)) return false;
    final day = DateTime(date.year, date.month, date.day);
    final from = DateTime.tryParse(startDate);
    final until = DateTime.tryParse(endDate);
    if (from != null && day.isBefore(from)) return false;
    if (until != null && day.isAfter(until)) return false;
    return true;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'medicineId': medicineId,
    'hour': hour,
    'minute': minute,
    'notes': notes,
    'dose': dose,
    'mealTiming': mealTiming,
    'weekdays': weekdays,
    'startDate': startDate,
    'endDate': endDate,
  };

  /// Compatible con las copias anteriores que solo tenían hora y nota.
  factory MedicineSchedule.fromJson(Map<String, dynamic> json) {
    final rawDays = json['weekdays'];
    final List<int> days;
    if (rawDays is List) {
      days = rawDays.whereType<num>().map((n) => n.toInt())
          .where((n) => n >= 1 && n <= 7).toSet().toList();
      days.sort();
    } else {
      days = <int>[1, 2, 3, 4, 5, 6, 7];
    }
    return MedicineSchedule(
      id: '${json['id'] ?? ''}',
      medicineId: '${json['medicineId'] ?? ''}',
      hour: (json['hour'] as num?)?.toInt() ?? 8,
      minute: (json['minute'] as num?)?.toInt() ?? 0,
      notes: '${json['notes'] ?? ''}',
      dose: '${json['dose'] ?? ''}',
      mealTiming: '${json['mealTiming'] ?? ''}',
      weekdays: days.isEmpty ? const [1, 2, 3, 4, 5, 6, 7] : days,
      startDate: '${json['startDate'] ?? ''}',
      endDate: '${json['endDate'] ?? ''}',
    );
  }
}
