import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/medicine.dart';
import '../models/family_profile.dart';

/// A single snapshot commits the related medicines, schedules and profiles together.
class MedicineStore extends ChangeNotifier {
  static const _key = 'medikit_snapshot_v2';
  static const _activeKey = 'medikit_active_profile_v2';
  List<Medicine> _medicines = [];
  List<MedicineSchedule> _schedules = [];
  List<FamilyProfile> _profiles = [FamilyProfile.personal];
  List<Medicine> get medicines => List.unmodifiable(_medicines);
  List<MedicineSchedule> get schedules => List.unmodifiable(_schedules);
  List<FamilyProfile> get profiles => List.unmodifiable(_profiles);
  String activeProfileId = FamilyProfile.personalId;
  FamilyProfile profileFor(String id) => _profiles.firstWhere((p) => p.id == id, orElse: () => FamilyProfile.personal);
  FamilyProfile get activeProfile => profileFor(activeProfileId);
  List<Medicine> get currentMedicines => _medicines.where((m) => m.profileId == activeProfileId).toList(growable:false);
  List<MedicineSchedule> get currentSchedules {
    final ids = currentMedicines.map((m) => m.id).toSet();
    return _schedules.where((s) => ids.contains(s.medicineId)).toList(growable:false);
  }
  bool isReady = false;
  String? loadWarning;
  int notificationRevision = 0;
  Future<void> _queue = Future<void>.value();
  Future<void> _serialize(Future<void> Function() operation) {
    final next = _queue.then((_) => operation());
    _queue = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      final snapshot = raw == null ? {
        'medicines': jsonDecode(prefs.getString('medikit_medicines_v1') ?? '[]'),
        'schedules': jsonDecode(prefs.getString('medikit_schedules_v1') ?? '[]'),
        'profiles': [FamilyProfile.personal.toJson()],
      } : Map<String,dynamic>.from(jsonDecode(raw) as Map);
      final parsed = _parse(snapshot);
      _medicines = parsed.$1; _schedules = parsed.$2; _profiles = parsed.$3;
      // Persist the migration immediately; retain old keys as a fallback.
      if(raw==null && !await prefs.setString(_key,jsonEncode(_snapshot(_medicines,_schedules,_profiles)))) {
        throw StateError('Could not save migration');
      }
      final active = prefs.getString(_activeKey);
      activeProfileId = _profiles.any((p) => p.id == active) ? active! : FamilyProfile.personalId;
    } catch (error) {
      loadWarning = 'Could not load saved data: $error';
    } finally { isReady = true; notifyListeners(); }
  }
  (List<Medicine>, List<MedicineSchedule>, List<FamilyProfile>) _parse(Map data) {
    final meds = (data['medicines'] as List).map((j) => Medicine.fromJson(Map<String,dynamic>.from(j as Map))).toList();
    final schedules = (data['schedules'] as List).map((j) => MedicineSchedule.fromJson(Map<String,dynamic>.from(j as Map))).toList();
    final profiles = ((data['profiles'] as List?) ?? [FamilyProfile.personal.toJson()]).map((j) => FamilyProfile.fromJson(Map<String,dynamic>.from(j as Map))).toList();
    if (!profiles.any((p)=>p.id==FamilyProfile.personalId)) profiles.insert(0, FamilyProfile.personal);
    final pids = profiles.map((p)=>p.id).toSet(), mids = meds.map((m)=>m.id).toSet();
    if (profiles.length > FamilyProfile.colors.length || profiles.any((p)=>p.id.isEmpty || !FamilyProfile.colors.contains(p.color) || (p.id != FamilyProfile.personalId && p.name.trim().isEmpty)) || profiles.map((p)=>p.color).toSet().length != profiles.length || pids.length != profiles.length || mids.length != meds.length || schedules.map((s)=>s.id).toSet().length != schedules.length ||
      meds.any((m)=>m.id.isEmpty || !pids.contains(m.profileId) || m.name.trim().isEmpty || m.quantity<0 || m.minimumStock<0) ||
      schedules.any((s)=>s.id.isEmpty || !mids.contains(s.medicineId) || s.hour < 0 || s.hour > 23 || s.minute < 0 || s.minute > 59 || s.weekdays.isEmpty || s.weekdays.any((d)=>d<1||d>7) || !_validDates(s))) {
      throw const FormatException('Invalid or inconsistent backup');
    }
    return (meds,schedules,profiles);
  }
  bool _validDates(MedicineSchedule s) {
    bool valid(String v) { final d=DateTime.tryParse(v); return v.isEmpty || (d!=null && formatDate(d)==v); }
    if(!valid(s.startDate)||!valid(s.endDate))return false;
    return s.startDate.isEmpty||s.endDate.isEmpty||s.startDate.compareTo(s.endDate)<=0;
  }
  Map<String,dynamic> _snapshot(List<Medicine> meds,List<MedicineSchedule> schedules,List<FamilyProfile> profiles) => {
    'format':'medikit-backup-v2', 'medicines':meds.map((m)=>m.toJson()).toList(),
    'schedules':schedules.map((s)=>s.toJson()).toList(), 'profiles':profiles.map((p)=>p.toJson()).toList(),
  };
  Future<void> _commit(List<Medicine> meds,List<MedicineSchedule> schedules,List<FamilyProfile> profiles, {bool recovery=false}) async {
    if (loadWarning != null && !recovery) throw StateError('Restore a valid backup before changing saved data.');
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_key,jsonEncode(_snapshot(meds,schedules,profiles)))) throw StateError('Could not save data');
    _medicines=meds; _schedules=schedules; _profiles=profiles; loadWarning=null;
    if (!_profiles.any((p)=>p.id==activeProfileId)) activeProfileId=FamilyProfile.personalId;
    notificationRevision++; notifyListeners();
  }
  Future<void> selectProfile(String id) => _serialize(() async {
    if (!_profiles.any((p)=>p.id==id)) throw StateError('Profile not found');
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_activeKey,id)) throw StateError('Could not select profile');
    activeProfileId=id; notifyListeners();
  });
  Future<void> saveProfile(FamilyProfile profile) => _serialize(() async {
    if (profile.name.trim().isEmpty || profile.name.length>40 || !FamilyProfile.colors.contains(profile.color)) throw const FormatException('Invalid profile');
    final next=List<FamilyProfile>.of(_profiles);
    final index=next.indexWhere((p)=>p.id==profile.id);
    if (next.any((p)=>p.id!=profile.id && p.color==profile.color)) throw StateError('This color is already assigned');
    if (index<0) { if(next.length>=FamilyProfile.colors.length) throw StateError('Profile limit reached'); next.add(profile); } else { next[index]=profile; }
    await _commit(_medicines,_schedules,next);
  });
  Future<void> deleteProfile(String id) => _serialize(() async {
    if (id==FamilyProfile.personalId || _medicines.any((m)=>m.profileId==id)) throw StateError('Remove this profile’s medicines first.');
    await _commit(_medicines,_schedules,_profiles.where((p)=>p.id!=id).toList());
  });
  Future<void> saveMedicine(Medicine medicine) => _serialize(() async {
    if (!_profiles.any((p)=>p.id==medicine.profileId) || medicine.name.trim().isEmpty || medicine.quantity<0 || medicine.minimumStock<0) throw StateError('Invalid medicine');
    final next=List<Medicine>.of(_medicines); final i=next.indexWhere((m)=>m.id==medicine.id);
    if(i<0) { next.insert(0,medicine); } else { if(next[i].profileId!=medicine.profileId) throw StateError('Cannot change medicine owner'); next[i]=medicine; }
    await _commit(next,_schedules,_profiles);
  });
  Future<void> deleteMedicine(String id) => _serialize(() => _commit(_medicines.where((m)=>m.id!=id).toList(),_schedules.where((s)=>s.medicineId!=id).toList(),_profiles));
  Future<void> updateQuantity(Medicine medicine,int change) => _serialize(() async {
    final i=_medicines.indexWhere((m)=>m.id==medicine.id); if(i<0) throw StateError('Medicine not found');
    final next=List<Medicine>.of(_medicines); final current=next[i];
    next[i]=current.copyWith(quantity:(current.quantity+change).clamp(0,999999).toInt());
    await _commit(next,_schedules,_profiles);
  });
  Future<void> saveSchedule(MedicineSchedule schedule) => _serialize(() async {
    if (!_medicines.any((m)=>m.id==schedule.medicineId) || schedule.hour<0 || schedule.hour>23 || schedule.minute<0 || schedule.minute>59 || schedule.weekdays.isEmpty || schedule.weekdays.any((d)=>d<1||d>7) || !_validDates(schedule)) throw const FormatException('Invalid schedule');
    final next=List<MedicineSchedule>.of(_schedules); final i=next.indexWhere((s)=>s.id==schedule.id);
    // A duplicate exact schedule would create duplicate alerts. Separate schedules may use other days or times.
    if(next.any((s)=>s.id!=schedule.id && s.medicineId==schedule.medicineId && s.hour==schedule.hour && s.minute==schedule.minute && s.startDate==schedule.startDate && s.endDate==schedule.endDate && setEquals(s.weekdays.toSet(),schedule.weekdays.toSet()))) throw StateError('This reminder already exists');
    if(i<0) {next.add(schedule);} else {next[i]=schedule;}
    await _commit(_medicines,next,_profiles);
  });
  Future<void> deleteSchedule(String id) => _serialize(() => _commit(_medicines,_schedules.where((s)=>s.id!=id).toList(),_profiles));
  String exportJson() => const JsonEncoder.withIndent('  ').convert(_snapshot(_medicines,_schedules,_profiles));
  Future<void> importJson(String raw) => _serialize(() async {
    final data=jsonDecode(raw);
    if(data is! Map || !['medikit-backup-v1','medikit-backup-v2'].contains(data['format'])) throw const FormatException('Unsupported MEDIKIT backup');
    final parsed=_parse(data); await _commit(parsed.$1,parsed.$2,parsed.$3,recovery:true);
  });
}
