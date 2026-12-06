import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/medicine.dart';

class DoseRecord {
  final String key, medicine, dose, status, profileId;
  final DateTime scheduled, recorded;
  const DoseRecord({required this.key, required this.medicine, required this.dose,
    required this.status, required this.scheduled, required this.recorded, this.profileId = 'personal'});
  Map<String, dynamic> toJson() => {'key': key, 'medicine': medicine, 'dose': dose,
    'status': status, 'profileId': profileId, 'scheduled': scheduled.toIso8601String(), 'recorded': recorded.toIso8601String()};
  factory DoseRecord.fromJson(Map<String, dynamic> j) => DoseRecord(key: j['key'] as String,
    medicine: j['medicine'] as String, dose: j['dose'] as String, status: j['status'] as String,
    profileId: (j['profileId'] as String?) ?? 'personal', scheduled: DateTime.parse(j['scheduled'] as String),
    recorded: DateTime.parse(j['recorded'] as String));
}

/// A separate preference per occurrence prevents different background actions
/// from overwriting the entire history. Async preferences bypass isolate caches.
class DoseHistory extends ChangeNotifier {
  static const prefix = 'medikit_dose_v2_';
  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();
  final Map<String, DoseRecord> _records = {};
  Future<void> _queue = Future<void>.value();
  bool ready = false;
  String? error;
  List<DoseRecord> get records => _records.values.toList()..sort((a,b) => b.recorded.compareTo(a.recorded));
  static DateTime scheduledAt(MedicineSchedule s, DateTime day) => DateTime(day.year, day.month, day.day, s.hour, s.minute);
  static String occurrenceKey(MedicineSchedule s, DateTime day) => '${s.id}:${s.medicineId}:${scheduledAt(s, day).toIso8601String()}';
  static String preferenceKey(String key) => '$prefix${base64Url.encode(utf8.encode(key))}';
  String? statusFor(MedicineSchedule s, DateTime day) => _records[occurrenceKey(s,day)]?.status;
  Future<void> _serialize(Future<void> Function() work) {
    final next = _queue.then((_) => work());
    _queue = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }
  Future<void> load() => _serialize(() async {
    try {
      final values = await _prefs.getAll();
      final next = <String,DoseRecord>{};
      for (final e in values.entries.where((e) => e.key.startsWith(prefix))) {
        try {
          final r = DoseRecord.fromJson(Map<String,dynamic>.from(jsonDecode(e.value as String) as Map));
          if (r.status == 'taken' || r.status == 'skipped') next[r.key] = r;
        } catch (_) { /* A malformed record must not hide the other records. */ }
      }
      _records..clear()..addAll(next); ready = true; error = null;
    } catch (e) { error = '$e'; }
    notifyListeners();
  });
  static Future<DoseRecord?> persist(MedicineSchedule s, Medicine m, DateTime day, String? status,
      {bool fromNotification = false, DateTime? now}) async {
    final current = now ?? DateTime.now();
    final due = scheduledAt(s, day);
    if (!s.activeOn(day) || s.medicineId != m.id || due.isAfter(current) ||
        ![null,'taken','skipped'].contains(status)) throw StateError('Dose not available');
    final prefs = SharedPreferencesAsync();
    final key = occurrenceKey(s,day), storageKey = preferenceKey(key);
    if (status == null) { await prefs.remove(storageKey); return null; }
    final previous = await prefs.getString(storageKey);
    if (previous != null) {
      try {
        final r = DoseRecord.fromJson(Map<String,dynamic>.from(jsonDecode(previous) as Map));
        // Repeated taps are idempotent. A stale notification also must not
        // overwrite an explicit decision made from the application.
        if (r.key == key && (r.status == status || fromNotification)) return r;
      } catch (_) {}
    }
    final record = DoseRecord(key:key, medicine:m.name, dose:s.dose, status:status,
      profileId:m.profileId, scheduled:due, recorded:current);
    await prefs.setString(storageKey,jsonEncode(record.toJson()));
    return record;
  }
  Future<void> setStatus(MedicineSchedule s, Medicine m, DateTime day, String? status) => _serialize(() async {
    if (!ready) throw StateError('History not ready');
    final record = await persist(s,m,day,status);
    final key = occurrenceKey(s,day);
    if (record == null) { _records.remove(key); } else { _records[key] = record; }
    notifyListeners();
  });
}
