import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../l10n.dart';
import 'medicine_store.dart';
import 'notification_planner.dart';
import 'reminder_action.dart';

/// Local, opt-in Android notifications. No remote server or medical advice.
/// The inexact mode avoids the highly restricted USE_EXACT_ALARM permission.
class MediKitNotifications extends ChangeNotifier {
  static const _enabledKey = 'medikit_notify_enabled_v1';
  static const _remindersKey = 'medikit_notify_reminders_v1';
  static const _expiryKey = 'medikit_notify_expiry_v1';
  static const _stockKey = 'medikit_notify_stock_v1';
  static const _stockSentKey = 'medikit_notify_stock_sent_v1';

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  SharedPreferences? _preferences;
  bool ready = false;
  bool enabled = false;
  bool reminders = true;
  bool expiry = true;
  bool stock = true;
  bool permissionGranted = false;
  int pendingCount = 0;
  String? error;
  bool _timezoneReady = false;
  bool _syncing = false;
  bool _queued = false;
  Set<String> _stockSent = {};

  static const _reminderDetails = NotificationDetails(android: AndroidNotificationDetails(
    'medikit_reminders_v1', 'Medication schedules',
    channelDescription: 'User-created medication schedule alerts',
    importance: Importance.high, priority: Priority.high,
    icon: 'ic_stat_medikit', visibility: NotificationVisibility.private,
  ));
  static const _expiryDetails = NotificationDetails(android: AndroidNotificationDetails(
    'medikit_expiry_v1', 'Expiration dates',
    channelDescription: 'Reminders to review package expiration dates',
    importance: Importance.defaultImportance, priority: Priority.defaultPriority,
    icon: 'ic_stat_medikit', visibility: NotificationVisibility.private,
  ));
  static const _stockDetails = NotificationDetails(android: AndroidNotificationDetails(
    'medikit_stock_v1', 'Low stock',
    channelDescription: 'Warnings when recorded stock reaches the chosen minimum',
    importance: Importance.defaultImportance, priority: Priority.defaultPriority,
    icon: 'ic_stat_medikit', visibility: NotificationVisibility.private,
  ));

  bool get canSchedule => ready && enabled && permissionGranted && _timezoneReady;
  bool get timezoneReady => _timezoneReady;

  Future<void> initialize({Future<void> Function()? onDoseRecorded}) async {
    try {
      _preferences = await SharedPreferences.getInstance();
      final prefs = _preferences!;
      enabled = prefs.getBool(_enabledKey) ?? false; // Consent is opt-in.
      reminders = prefs.getBool(_remindersKey) ?? true;
      expiry = prefs.getBool(_expiryKey) ?? true;
      stock = prefs.getBool(_stockKey) ?? true;
      _stockSent = (prefs.getStringList(_stockSentKey) ?? []).toSet();
      tzdata.initializeTimeZones();
      try {
        final timezoneInfo = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(timezoneInfo.identifier));
        _timezoneReady = true;
      } catch (e) {
        error = 'Could not determine the phone time zone: $e';
      }
      await _plugin.initialize(
        const InitializationSettings(android: AndroidInitializationSettings('ic_stat_medikit')),
        onDidReceiveNotificationResponse: (response) async {
          if (response.actionId == markTakenAction && await recordNotificationTaken(response.payload)) {
            await onDoseRecorded?.call();
          }
        },
        onDidReceiveBackgroundNotificationResponse: medikitNotificationActionBackground,
      );
      permissionGranted = await _notificationsAreEnabled();
    } catch (e) {
      error = 'Notification initialization failed: $e';
    } finally {
      ready = true;
      notifyListeners();
    }
  }

  Future<bool> _notificationsAreEnabled() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
    return await android?.areNotificationsEnabled() ?? false;
  }

  Future<void> refreshTimezoneAndSync(MedicineStore store) async {
    if (!ready) return;
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
      _timezoneReady = true;
      await sync(store);
    } catch (e) {
      error = 'Could not refresh the time zone: $e';
      notifyListeners();
    }
  }

  Future<void> refreshPermission() async {
    if (!ready) return;
    try {
      permissionGranted = await _notificationsAreEnabled();
      notifyListeners();
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  Future<bool> setEnabled(bool value, MedicineStore store) async {
    if (!ready || !_timezoneReady) {
      error ??= 'Notification service or phone time zone unavailable.';
      notifyListeners();
      return false;
    }
    try {
      if (value) {
        final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
        permissionGranted = await android?.requestNotificationsPermission() ?? false;
        if (!permissionGranted) {
          error = 'Notification permission was not granted.';
          notifyListeners();
          return false;
        }
      }
      enabled = value;
      await _preferences?.setBool(_enabledKey, value);
      if (!value) {
        _stockSent.clear();
        await _preferences?.setStringList(_stockSentKey, const []);
      }
      error = null;
      notifyListeners();
      await sync(store);
      return true;
    } catch (e) {
      error = 'Failed to update notification settings: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> setCategory(String category, bool value, MedicineStore store) async {
    if (category == 'reminders') {
      reminders = value;
      await _preferences?.setBool(_remindersKey, value);
    } else if (category == 'expiry') {
      expiry = value;
      await _preferences?.setBool(_expiryKey, value);
    } else if (category == 'stock') {
      stock = value;
      await _preferences?.setBool(_stockKey, value);
    } else {
      return;
    }
    notifyListeners();
    await sync(store);
  }

  /// Multiple store changes are serialized; an in-flight sync never races
  /// against cancellation from another one.
  Future<void> sync(MedicineStore store) async {
    if (!ready) return;
    _queued = true;
    if (_syncing) return;
    _syncing = true;
    try {
      do {
        _queued = false;
        await _performSync(store);
      } while (_queued);
    } finally {
      _syncing = false;
    }
  }

  Future<void> _performSync(MedicineStore store) async {
    try {
      permissionGranted = await _notificationsAreEnabled();
      // MEDIKIT only uses this plugin for its own notifications.
      pendingCount = 0;
      if (!canSchedule) {
        // Disable both queued and visible notifications.
        await _plugin.cancelAll();
        notifyListeners();
        return;
      }
      await _plugin.cancelAllPendingNotifications();
      if (!stock) {
        for (final id in _stockSent) {
          await _plugin.cancel(medikitNotificationId('stock:$id'));
        }
        _stockSent.clear();
        await _preferences?.setStringList(_stockSentKey, const []);
      }
      final notices = NotificationPlanner.build(
        medicines: store.medicines,
        schedules: store.schedules,
        now: DateTime.now(),
        includeReminders: reminders,
        includeExpiry: expiry,
      );
      final schedulesById = {for (final s in store.schedules) s.id: s};
      final medicinesById = {for (final m in store.medicines) m.id: m};
      for (final item in notices) {
        final es = appLanguage.value == 'es';
        final profile = store.profileFor(item.profileId);
        final person = profile.name.isEmpty ? (es ? 'Mi perfil' : 'My profile') : profile.name;
        final title = item.type == 'reminder'
            ? (es ? 'Hora del medicamento · $person' : 'Medication reminder · $person')
            : (es ? 'Revisa la caducidad · $person' : 'Check expiration date · $person');
        final body = item.type == 'reminder'
            ? (item.detail.isEmpty ? item.medicineName : '${item.medicineName} · ${item.detail}')
            : (es ? '${item.medicineName}: ${item.detail} día(s) para la fecha registrada.'
                  : '${item.medicineName}: ${item.detail} day(s) until recorded expiration.');
        final when = tz.TZDateTime(tz.local, item.when.year, item.when.month,
          item.when.day, item.when.hour, item.when.minute);
        final schedule = schedulesById[item.scheduleId];
        final med = schedule == null ? null : medicinesById[schedule.medicineId];
        final actionable = item.type == 'reminder' && schedule != null && med != null;
        final details = actionable ? NotificationDetails(android: AndroidNotificationDetails(
          'medikit_reminders_v1', 'Medication schedules',
          channelDescription: 'User-created medication schedule alerts',
          importance: Importance.high, priority: Priority.high,
          icon: 'ic_stat_medikit', visibility: NotificationVisibility.private,
          actions: [AndroidNotificationAction(markTakenAction, es ? 'Ya lo tomé' : 'Taken',
            showsUserInterface: false, cancelNotification: true)],
        )) : item.type == 'reminder' ? _reminderDetails : _expiryDetails;
        await _plugin.zonedSchedule(
          medikitNotificationId(item.key), title, body, when, details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: item.repeatsWeekly ? DateTimeComponents.dayOfWeekAndTime : null,
          payload: actionable ? reminderPayload(schedule, med, item.when, item.repeatsWeekly) : item.key,
        );
        pendingCount++;
      }
      if (stock) {
        final currentlyLow = store.medicines
            .where((m) => m.lowStock).map((m) => m.id).toSet();
        // Reset the latch when stock is restored or the medicine is deleted.
        for (final previous in _stockSent.difference(currentlyLow)) {
          await _plugin.cancel(medikitNotificationId('stock:$previous'));
        }
        _stockSent.removeWhere((id) => !currentlyLow.contains(id));
        for (final medicine in store.medicines.where((m) => m.lowStock)) {
          if (_stockSent.contains(medicine.id)) continue;
          final es = appLanguage.value == 'es';
          final owner = store.profileFor(medicine.profileId);
          final person = owner.name.isEmpty ? (es ? 'Mi perfil' : 'My profile') : owner.name;
          await _plugin.show(
            medikitNotificationId('stock:${medicine.id}'),
            es ? 'Existencias bajas · ${store.profileFor(medicine.profileId).name.isEmpty ? 'Mi perfil' : store.profileFor(medicine.profileId).name}' : 'Low stock · ${store.profileFor(medicine.profileId).name.isEmpty ? 'My profile' : store.profileFor(medicine.profileId).name}',
            es ? '$person · ${medicine.name}: ${medicine.quantity} unidades restantes (mínimo ${medicine.minimumStock}).'
               : '$person · ${medicine.name}: ${medicine.quantity} remaining (minimum ${medicine.minimumStock}).',
            _stockDetails, payload: 'stock:${medicine.id}',
          );
          _stockSent.add(medicine.id);
        }
        await _preferences?.setStringList(_stockSentKey, _stockSent.toList());
      }
      error = null;
    } catch (e) {
      error = 'Could not schedule all notifications: $e';
    } finally {
      notifyListeners();
    }
  }

  Future<bool> sendTest() async {
    if (!canSchedule) return false;
    try {
      final es = appLanguage.value == 'es';
      await _plugin.show(2000000100,
        es ? 'Prueba de MEDIKIT' : 'MEDIKIT test',
        es ? 'Las notificaciones están activadas.' : 'Notifications are enabled.',
        _reminderDetails, payload: 'test');
      return true;
    } catch (e) {
      error = 'Test notification failed: $e';
      notifyListeners();
      return false;
    }
  }
}
