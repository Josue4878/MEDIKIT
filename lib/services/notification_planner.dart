import '../models/medicine.dart';

/// A deterministic, Flutter-independent representation of what Android should
/// schedule. Keeping it separate allows timezone and edge-case unit tests.
class PlannedNotice {
  final String key;
  final String type;
  final DateTime when;
  final String medicineName;
  final String detail;
  final String profileId;
  final String? scheduleId;
  final bool repeatsWeekly;

  const PlannedNotice({
    required this.key,
    required this.type,
    required this.when,
    required this.medicineName,
    this.detail = '',
    this.profileId = 'personal',
    this.scheduleId,
    this.repeatsWeekly = false,
  });
}

/// Stable Android notification id, identical after app and phone restarts.
int medikitNotificationId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

class NotificationPlanner {
  // Bounded date ranges need one-shot alarms. Rebuild whenever MEDIKIT opens.
  static const int boundedHorizonDays = 120;
  static const int maxPending = 250;

  static List<PlannedNotice> build({
    required List<Medicine> medicines,
    required List<MedicineSchedule> schedules,
    required DateTime now,
    bool includeReminders = true,
    bool includeExpiry = true,
  }) {
    final output = <PlannedNotice>[];
    final byId = {for (final m in medicines) m.id: m};

    if (includeReminders) {
      for (final s in schedules) {
        final medicine = byId[s.medicineId];
        if (medicine == null || s.weekdays.isEmpty || s.hour < 0 ||
            s.hour > 23 || s.minute < 0 || s.minute > 59) {
          continue;
        }
        final end = DateTime.tryParse(s.endDate);
        final start = DateTime.tryParse(s.startDate);
        if (end == null) {
          // Seven repeatable alarms at most for a schedule without an end.
          // A future start date is respected by choosing the first occurrence.
          for (final weekday in s.weekdays.toSet()) {
            if (weekday < 1 || weekday > 7) continue;
            DateTime first = DateTime(now.year, now.month, now.day, s.hour, s.minute);
            for (var n = 0; n < 3660; n++) {
              if (first.isAfter(now) && first.weekday == weekday &&
                  (start == null || !first.isBefore(start))) break;
              first = DateTime(first.year, first.month, first.day + 1, s.hour, s.minute);
            }
            if (!first.isAfter(now) ||
                (start != null && first.isBefore(start))) continue;
            output.add(PlannedNotice(
              key: 'med:${s.id}:weekly:$weekday', type: 'reminder',
              when: first, medicineName: medicine.name, profileId: medicine.profileId, scheduleId: s.id,
              detail: [if (s.dose.isNotEmpty) s.dose, if (s.notes.isNotEmpty) s.notes].join(' · '),
              repeatsWeekly: true,
            ));
          }
        } else {
          // Respect an end date. Android cannot auto-stop repeating weekly
          // alarms by date, so only future occurrences are scheduled.
          for (var offset = 0; offset < boundedHorizonDays; offset++) {
            final day = DateTime(now.year, now.month, now.day + offset);
            if (!s.activeOn(day)) continue;
            final when = DateTime(day.year, day.month, day.day, s.hour, s.minute);
            if (!when.isAfter(now)) continue;
            output.add(PlannedNotice(
              key: 'med:${s.id}:date:${formatDate(day)}', type: 'reminder',
              when: when, medicineName: medicine.name, profileId: medicine.profileId, scheduleId: s.id,
              detail: [if (s.dose.isNotEmpty) s.dose, if (s.notes.isNotEmpty) s.notes].join(' · '),
            ));
          }
        }
      }
    }
    if (includeExpiry) {
      for (final med in medicines) {
        final date = med.expiryDate;
        if (date == null) continue;
        for (final daysBefore in [30, 7, 1, 0]) {
          final day = DateTime(date.year, date.month, date.day - daysBefore);
          final when = DateTime(day.year, day.month, day.day, 9);
          if (!when.isAfter(now)) continue;
          output.add(PlannedNotice(
            key: 'expiry:${med.id}:$daysBefore', type: 'expiry',
            when: when, medicineName: med.name, profileId: med.profileId,
            detail: daysBefore.toString(),
          ));
        }
      }
    }
    output.sort((a, b) => a.when.compareTo(b.when));
    return output.take(maxPending).toList(growable: false);
  }
}
