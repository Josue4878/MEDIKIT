import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/medicine.dart';

/// Los datos se guardan exclusivamente en este dispositivo.
class MedicineStore extends ChangeNotifier {
  static const _medicinesKey = 'medikit_medicines_v1';
  static const _schedulesKey = 'medikit_schedules_v1';
  final List<Medicine> medicines = [];
  final List<MedicineSchedule> schedules = [];
  bool isReady = false;
  String? loadWarning;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final medicinesRaw = jsonDecode(prefs.getString(_medicinesKey) ?? '[]') as List;
      final schedulesRaw = jsonDecode(prefs.getString(_schedulesKey) ?? '[]') as List;
      medicines
        ..clear()
        ..addAll(medicinesRaw.map((j) => Medicine.fromJson(Map<String, dynamic>.from(j as Map))));
      schedules
        ..clear()
        ..addAll(schedulesRaw.map((j) => MedicineSchedule.fromJson(Map<String, dynamic>.from(j as Map))));
    } catch (error) {
      loadWarning = 'No se pudieron leer todos los datos: $error';
    } finally {
      isReady = true;
      notifyListeners();
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    final medicinesOK = await prefs.setString(
      _medicinesKey, jsonEncode(medicines.map((m) => m.toJson()).toList()),
    );
    final schedulesOK = await prefs.setString(
      _schedulesKey, jsonEncode(schedules.map((s) => s.toJson()).toList()),
    );
    if (!medicinesOK || !schedulesOK) throw StateError('No se pudieron guardar los datos.');
    notifyListeners();
  }

  Future<void> saveMedicine(Medicine medicine) async {
    final index = medicines.indexWhere((m) => m.id == medicine.id);
    if (index == -1) {
      medicines.insert(0, medicine);
    } else {
      medicines[index] = medicine;
    }
    await _save();
  }

  Future<void> deleteMedicine(String id) async {
    medicines.removeWhere((m) => m.id == id);
    schedules.removeWhere((s) => s.medicineId == id);
    await _save();
  }

  Future<void> updateQuantity(Medicine medicine, int change) async {
    await saveMedicine(medicine.copyWith(
      quantity: (medicine.quantity + change).clamp(0, 999999).toInt(),
    ));
  }

  Future<void> saveSchedule(MedicineSchedule schedule) async {
    if (!medicines.any((m) => m.id == schedule.medicineId)) {
      throw StateError('Primero registra el medicamento en tu botiquín.');
    }
    if (schedule.hour < 0 || schedule.hour > 23 ||
        schedule.minute < 0 || schedule.minute > 59 ||
        schedule.weekdays.isEmpty) {
      throw const FormatException('El horario o los días seleccionados no son válidos.');
    }
    final previous = List<MedicineSchedule>.from(schedules);
    final index = schedules.indexWhere((s) => s.id == schedule.id);
    if (index == -1) {
      schedules.add(schedule);
    } else {
      schedules[index] = schedule;
    }
    try {
      await _save();
    } catch (_) {
      schedules..clear()..addAll(previous);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteSchedule(String id) async {
    final previous = List<MedicineSchedule>.from(schedules);
    schedules.removeWhere((s) => s.id == id);
    try {
      await _save();
    } catch (_) {
      schedules..clear()..addAll(previous);
      notifyListeners();
      rethrow;
    }
  }

  String exportJson() => const JsonEncoder.withIndent('  ').convert({
    'format': 'medikit-backup-v1',
    'medicines': medicines.map((m) => m.toJson()).toList(),
    'schedules': schedules.map((s) => s.toJson()).toList(),
  });

  Future<void> importJson(String raw) async {
    final data = jsonDecode(raw);
    if (data is! Map || data['format'] != 'medikit-backup-v1') {
      throw const FormatException('No es una copia de MEDIKIT compatible.');
    }
    final medicinesData = (data['medicines'] as List)
        .map((j) => Medicine.fromJson(Map<String, dynamic>.from(j as Map))).toList();
    final schedulesData = (data['schedules'] as List)
        .map((j) => MedicineSchedule.fromJson(Map<String, dynamic>.from(j as Map))).toList();
    medicines
      ..clear()
      ..addAll(medicinesData);
    schedules
      ..clear()
      ..addAll(schedulesData);
    await _save();
  }
}
