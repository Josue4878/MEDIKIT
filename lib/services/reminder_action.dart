import 'dart:convert';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/medicine.dart';
import 'dose_history.dart';

const markTakenAction = 'medikit_mark_taken';

/// Include the original schedule and owner so an old notification cannot
/// accidentally register a dose for a different or edited schedule.
String reminderPayload(MedicineSchedule schedule, Medicine medicine, DateTime first, bool weekly) => jsonEncode({
  'v': 2, 'schedule': schedule.toJson(), 'profileId': medicine.profileId,
  'medicineName': medicine.name, 'first': first.toIso8601String(), 'weekly': weekly,
});

/// Resolve the concrete occurrence represented by a repeating Android alert.
/// A repeated notification with the same ID replaces the previous week's alert.
DateTime? reminderOccurrence(DateTime first, bool weekly, DateTime now) {
  if (first.isAfter(now)) return null;
  if (!weekly) return first;
  final day = DateTime(now.year, now.month, now.day, first.hour, first.minute);
  final delta = (day.weekday - first.weekday + 7) % 7;
  var due = DateTime(day.year, day.month, day.day - delta, first.hour, first.minute);
  if (due.isAfter(now)) due = DateTime(due.year,due.month,due.day-7,first.hour,first.minute);
  return due.isBefore(first) ? null : due;
}

Future<bool> recordNotificationTaken(String? payload, {DateTime? now}) async {
  if (payload == null) return false;
  try {
    final data = Map<String,dynamic>.from(jsonDecode(payload) as Map);
    if (data['v'] != 2) return false;
    final expected = MedicineSchedule.fromJson(Map<String,dynamic>.from(data['schedule'] as Map));
    final first = DateTime.parse(data['first'] as String);
    final current = now ?? DateTime.now();
    final due = reminderOccurrence(first, data['weekly'] == true, current);
    if (due == null || current.difference(due) >= const Duration(hours: 24)) return false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    if (prefs.getBool('medikit_notify_enabled_v1') != true || prefs.getBool('medikit_notify_reminders_v1') == false) return false;
    final snapshot = prefs.getString('medikit_snapshot_v2');
    final source = snapshot == null ? {
      'medicines': jsonDecode(prefs.getString('medikit_medicines_v1') ?? '[]'),
      'schedules': jsonDecode(prefs.getString('medikit_schedules_v1') ?? '[]'),
    } : Map<String,dynamic>.from(jsonDecode(snapshot) as Map);
    final schedules = (source['schedules'] as List).map((j) => MedicineSchedule.fromJson(Map<String,dynamic>.from(j as Map)));
    final matching = schedules.where((s) => s.id == expected.id);
    if (matching.length != 1) return false;
    final schedule = matching.first;
    if (jsonEncode(schedule.toJson()) != jsonEncode(expected.toJson()) || !schedule.activeOn(due)) return false;
    final meds = (source['medicines'] as List).map((j) => Medicine.fromJson(Map<String,dynamic>.from(j as Map)));
    final owners = meds.where((m) => m.id == schedule.medicineId && m.profileId == data['profileId'] && m.name == data['medicineName']);
    if (owners.length != 1) return false;
    await DoseHistory.persist(schedule,owners.first,due,'taken',fromNotification:true,now:current);
    return true;
  } catch (e) { debugPrint('MEDIKIT reminder action failed: $e'); return false; }
}

@pragma('vm:entry-point')
void medikitNotificationActionBackground(NotificationResponse response) async {
  DartPluginRegistrant.ensureInitialized();
  if (response.actionId == markTakenAction) await recordNotificationTaken(response.payload);
}
