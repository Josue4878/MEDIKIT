import 'package:flutter/material.dart';
import 'l10n.dart';
import 'models/medicine.dart';
import 'services/medikit_notifications.dart';
import 'services/medicine_store.dart';
import 'services/notification_planner.dart';
import 'theme.dart';
import 'features/family_profiles.dart';
import 'features/access_screen.dart';

/// In-app overview of current warnings and future local reminders.
/// This is not a history of delivered notifications.
class NotificationCenterScreen extends StatelessWidget {
  final MedicineStore store;
  final MediKitNotifications notifications;
  const NotificationCenterScreen({super.key, required this.store,
    required this.notifications});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([store, notifications, appLanguage]),
    builder: (context, _) {
      final low = store.medicines.where((m) => m.lowStock).toList();
      final expiring = store.medicines.where((m) => m.nearExpiry || m.expired).toList();
      final planned = NotificationPlanner.build(
        medicines: store.medicines, schedules: store.schedules,
        now: DateTime.now(), includeReminders: true, includeExpiry: true,
      );
      return Scaffold(
        appBar: AppBar(title: Text(t('notification_center'))),
        body: ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 28), children: [
          Card(child: Column(children: [
            SwitchListTile.adaptive(
              secondary: Icon(Icons.notifications_active_outlined, color: pine),
              title: Text(t('notify_enable')),
              subtitle: Text(notifications.enabled && notifications.permissionGranted
                  ? t('notify_on') : t('notify_off')),
              value: notifications.enabled,
              onChanged: (value) async {
                final ok = await notifications.setEnabled(value, store);
                if (!ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(t('notify_permission_hint'))));
                }
              },
            ),
            const Divider(height: 1),
            SwitchListTile.adaptive(
              title: Text(t('notify_reminders')),
              subtitle: Text(t('notify_reminders_detail')),
              value: notifications.reminders,
              onChanged: (v) => notifications.setCategory('reminders', v, store),
            ),
            SwitchListTile.adaptive(
              title: Text(t('notify_expiry')),
              value: notifications.expiry,
              onChanged: (v) => notifications.setCategory('expiry', v, store),
            ),
            SwitchListTile.adaptive(
              title: Text(t('notify_stock')),
              value: notifications.stock,
              onChanged: (v) => notifications.setCategory('stock', v, store),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Wrap(spacing: 10, runSpacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: notifications.canSchedule ? () async {
                    final success = await notifications.sendTest();
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(t(success ? 'notify_test_success' : 'notify_test_failed'))));
                  } : null,
                  icon: const Icon(Icons.notifications_outlined),
                  label: Text(t('notify_test')),
                ),
                TextButton.icon(
                  onPressed: () async {
                    await notifications.refreshPermission();
                    await notifications.sync(store);
                  },
                  icon: const Icon(Icons.refresh), label: Text(t('notify_refresh')),
                ),
              ]),
            ),
          ])),
          const SizedBox(height: 8),
          if (notifications.error != null) Card(
            color: const Color(0xFFFFF1E5),
            child: Padding(padding: const EdgeInsets.all(14),
              child: Text(tr('No se pudieron actualizar todos los avisos. Revisa los permisos e inténtalo de nuevo.','Could not update all alerts. Check permissions and try again.'), style: const TextStyle(color: Colors.brown))),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(6, 8, 6, 12), child: Text(
            '${t('notify_scheduled')}: ${notifications.pendingCount}',
            style: const TextStyle(color: muted, fontSize: 13))),
          _heading(t('notify_attention')),
          if (low.isEmpty && expiring.isEmpty) Padding(
            padding: const EdgeInsets.all(12), child: Text(t('notify_no_alerts'))),
          ...low.map((m) => _warningTile(Icons.inventory_2_outlined, m.name,
                '${profileName(store.profileFor(m.profileId))} · ${t('notify_low_prefix')}: ${m.quantity} / ${m.minimumStock}', danger)),
          ...expiring.map((m) => _warningTile(Icons.event_busy_outlined, m.name,
                '${profileName(store.profileFor(m.profileId))} · ${t('expiry')}: ${m.expiry}', warning)),
          const SizedBox(height: 16),
          _heading(t('notify_next')),
          if (planned.isEmpty) Padding(padding: const EdgeInsets.all(12),
            child: Text(t('notify_no_future'))),
          ...planned.take(8).map((item) => Card(child: ListTile(
            leading: Icon(item.type == 'reminder'
                ? Icons.alarm_outlined : Icons.calendar_month_outlined, color: pine),
            title: Text(item.medicineName, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${profileName(store.profileFor(item.profileId))} · ${formatDate(item.when)} · '
                '${item.when.hour.toString().padLeft(2, '0')}:'
                '${item.when.minute.toString().padLeft(2, '0')}'
                '${item.repeatsWeekly ? ' · ${t('notify_weekly')}' : ''}'),
          ))),
          const SizedBox(height: 20),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(t('notify_limitations'), style: const TextStyle(
              fontSize: 12, color: muted, height: 1.5))),
        ]),
      );
    },
  );

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(5, 8, 5, 10),
    child: Text(title, style: const TextStyle(
      color: navy, fontSize: 18, fontWeight: FontWeight.w900)),
  );
  Widget _warningTile(IconData icon, String title, String subtitle, Color color) =>
      Card(child: ListTile(leading: Icon(icon, color: color),
        title: Text(title), subtitle: Text(subtitle)));
}
