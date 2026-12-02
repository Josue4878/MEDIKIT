import 'package:flutter_test/flutter_test.dart';
import 'package:medikit/models/medicine.dart';
import 'package:medikit/services/notification_planner.dart';

void main() {
  final med = Medicine(id: 'm1', name: 'Paracetamol', quantity: 100,
    expiry: '2027-06-30', createdAt: DateTime(2026));

  test('stable notification IDs survive rebuilds', () {
    expect(medikitNotificationId('med:m1:weekly:2'),
      medikitNotificationId('med:m1:weekly:2'));
    expect(medikitNotificationId('med:m1:weekly:2'), isNot(0));
  });

  test('a weekly schedule creates selected day alarms only', () {
    final s = MedicineSchedule(id: 's1', medicineId: 'm1', hour: 8,
      minute: 30, weekdays: [1, 3, 5], dose: '1 tableta');
    final notices = NotificationPlanner.build(medicines: [med],
      schedules: [s], now: DateTime(2026, 12, 1, 12), includeExpiry: false);
    expect(notices.length, 3);
    expect(notices.every((n) => n.repeatsWeekly), isTrue);
    expect(notices.map((n) => n.when.weekday).toSet(), {1, 3, 5});
    expect(notices.every((n) => n.when.isAfter(DateTime(2026, 12, 1, 12))), isTrue);
  });

  test('bounded schedule respects last date and never repeats indefinitely', () {
    final s = MedicineSchedule(id: 's2', medicineId: 'm1', hour: 20,
      minute: 0, startDate: '2026-12-05', endDate: '2026-12-07');
    final notices = NotificationPlanner.build(medicines: [med],
      schedules: [s], now: DateTime(2026, 12, 1), includeExpiry: false);
    expect(notices.length, 3);
    expect(notices.every((n) => !n.repeatsWeekly), isTrue);
    expect(notices.last.when.day, 7);
  });

  test('expiration alerts are distinct from dose amounts', () {
    final notices = NotificationPlanner.build(medicines: [med], schedules: [],
      now: DateTime(2027, 6, 20), includeReminders: false);
    expect(notices.map((n) => n.detail).toList(), ['7', '1', '0']);
    expect(notices.every((n) => n.type == 'expiry'), isTrue);
  });

  test('expired products cannot schedule past alerts', () {
    final old = Medicine(id: 'old', name: 'Medicine', expiry: '2020-01-01',
      createdAt: DateTime(2019));
    expect(NotificationPlanner.build(medicines: [old], schedules: [],
      now: DateTime(2026, 12, 1)), isEmpty);
  });
}
