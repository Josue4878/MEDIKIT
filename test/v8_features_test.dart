import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:medikit/models/medicine.dart';
import 'package:medikit/models/family_profile.dart';
import 'package:medikit/services/medicine_store.dart';
import 'package:medikit/services/manual_catalog.dart';
import 'package:medikit/services/dose_history.dart';
import 'package:medikit/services/notification_planner.dart';
import 'package:medikit/services/reminder_action.dart';
import 'dart:convert';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Legacy medicine is assigned to personal profile and profiles are isolated', () async {
    final old = Medicine(id: 'old', name: 'Paracetamol', createdAt: DateTime(2026));
    SharedPreferences.setMockInitialValues({'medikit_medicines_v1': jsonEncode([old.toJson()..remove('profileId')])});
    final store = MedicineStore();
    await store.load();
    expect(store.loadWarning, isNull);
    expect(store.currentMedicines.single.profileId, FamilyProfile.personalId);
    await store.saveProfile(const FamilyProfile(id: 'mom', name: 'Mama', color: 0xFF536DB5));
    await store.selectProfile('mom');
    expect(store.currentMedicines, isEmpty);
    await store.saveMedicine(Medicine(id: 'm2', profileId: 'mom', name: 'Ibuprofen', createdAt: DateTime(2026)));
    await store.saveSchedule(const MedicineSchedule(id: 's1', medicineId: 'm2', hour: 8, minute: 0));
    expect(store.currentSchedules.single.medicineId, 'm2');
    await expectLater(store.deleteProfile('mom'), throwsStateError);
    await store.selectProfile(FamilyProfile.personalId);
    expect(store.currentMedicines.single.id, 'old');
    expect(store.currentSchedules, isEmpty);
    expect(store.schedules, hasLength(1));
    final restored = MedicineStore();
    await restored.load();
    expect(restored.medicines, hasLength(2));
    expect(restored.profiles, hasLength(2));
    store.dispose(); restored.dispose();
  });

  test('Catalog prefix suggestions require three characters and prefer local matches', () {
    final catalog = ManualCatalog.forTesting([
      ['paracetamol', 'Paracetamol', '500 mg', 'Tablet', 'ARCSA_ECUADOR'],
      ['paracetamol', 'Paracetamol', '250 mg', 'Tablet', 'OTHER'],
      ['zinc', 'Zinc', '10 mg', 'Tablet', 'OTHER'],
    ]);
    expect(catalog.suggest('pa'), isEmpty);
    final matches = catalog.suggest('par');
    expect(matches, hasLength(2));
    expect(matches.first.source, 'ARCSA_ECUADOR');
    expect(catalog.suggest('zzz'), isEmpty);
  });

  test('Reminders include all owners, irrespective of selected profile', () {
    final medicines = [Medicine(id: 'm1', profileId: 'mom', name: 'A', createdAt: DateTime(2026)), Medicine(id: 'm2', name: 'B', createdAt: DateTime(2026))];
    final schedules = [const MedicineSchedule(id: 's1', medicineId: 'm1', hour: 8, minute: 0), const MedicineSchedule(id: 's2', medicineId: 'm2', hour: 9, minute: 0)];
    final planned = NotificationPlanner.build(medicines: medicines, schedules: schedules, now: DateTime(2026,12,3), includeExpiry: false);
    expect(planned.map((p)=>p.profileId).toSet(), {'mom','personal'});
    expect(planned.map((p)=>p.key).toSet().length, planned.length);
  });

  test('Dose identity is stable and distinct across days and schedules', () {
    const s = MedicineSchedule(id: 's1', medicineId: 'm1', hour: 8, minute: 0);
    expect(DoseHistory.occurrenceKey(s, DateTime(2026,12,3,9)), DoseHistory.occurrenceKey(s,DateTime(2026,12,3,20)));
    expect(DoseHistory.occurrenceKey(s,DateTime(2026,12,3)), isNot(DoseHistory.occurrenceKey(s,DateTime(2026,12,4))));
    final first = DateTime(2026,12,3,8);
    expect(reminderOccurrence(first,true,DateTime(2026,12,10,9)), DateTime(2026,12,10,8));
    expect(reminderOccurrence(first,false,DateTime(2026,12,3,7)), isNull);
  });
}
