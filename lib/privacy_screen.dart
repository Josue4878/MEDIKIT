import 'package:flutter/material.dart';
import 'l10n.dart';
import 'theme.dart';

/// Transparent in-app description; a publicly hosted privacy-policy URL must
/// still be added before Google Play release.
class MedikitPrivacyScreen extends StatelessWidget {
  const MedikitPrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final es = appLanguage.value == 'es';
    final sections = es ? <(String, String)>[
      ('Información almacenada',
       'Los perfiles familiares, nombres de medicamentos, fechas, existencias, horarios y registros de tomas que registras se guardan en el almacenamiento local de la aplicación. En esta versión se usa SharedPreferences y no una base cifrada de historiales médicos.'),
      ('Acceso local', 'La contraseña protege el acceso a la interfaz, pero no cifra la base de datos. Guarda el código de recuperación fuera de la aplicación.'),
      ('Cámara y OCR',
       'MEDIKIT utiliza Google ML Kit para reconocer texto de fotografías de medicamentos. La cuenta local es opcional; no se necesita un servidor de MEDIKIT para procesar las fotos. Algunos SDK de terceros pueden recopilar telemetría o diagnósticos conforme a sus políticas.'),
      ('Notificaciones',
       'Los avisos son locales y opcionales. Solo se programan después de activar el permiso. Los títulos pueden incluir nombres de medicamentos; Android puede ocultar su contenido en la pantalla de bloqueo.'),
      ('Respaldo y eliminación',
       'La función de respaldo JSON copia los perfiles, medicamentos y horarios. No incluye la contraseña, el código de recuperación ni el historial de tomas. Puedes borrar un medicamento, sus horarios o desinstalar la app. Comprueba las copias que hayas exportado por separado.'),
      ('Limitaciones',
       'MEDIKIT es una herramienta de organización. No identifica auténticamente un producto, no prescribe tratamientos y no sustituye al profesional sanitario. Los avisos pueden retrasarse por Android.'),
    ] : <(String, String)>[
      ('Information stored',
       'Family profiles, medicine names, dates, inventory, schedules and dose history are stored in local app storage. This version uses SharedPreferences rather than an encrypted medical records database.'),
      ('Local access', 'The password protects access to the interface but does not encrypt the database. Keep your recovery code outside the app.'),
      ('Camera and OCR',
       'MEDIKIT uses Google ML Kit to read text in medicine photos. The local account is optional; no MEDIKIT backend is needed for the photos. Third-party SDKs may collect telemetry or diagnostics under their own terms.'),
      ('Notifications',
       'Local alerts are optional and scheduled only after you grant permission. Their content can include medication names; Android can conceal content on the lock screen.'),
      ('Backups and deletion',
       'JSON backup copies profiles, medicines and schedules, not passwords, recovery codes or dose history. You can delete medicines and their schedules, or uninstall MEDIKIT. Separately exported backups remain outside the app.'),
      ('Limitations',
       'MEDIKIT is an organization tool. It does not authenticate medicines, prescribe treatment or replace professional advice. Android can delay alerts.'),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(t('privacy_title'))),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        ...sections.map((pair) => Card(child: Padding(
          padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pair.$1, style: const TextStyle(fontSize: 16,
                fontWeight: FontWeight.w800, color: navy)),
              const SizedBox(height: 8),
              Text(pair.$2, style: const TextStyle(color: muted, height: 1.5)),
            ],
          ),
        ))),
        const SizedBox(height: 12),
        Text(t('privacy_policy_required'), style: const TextStyle(
          color: muted, fontSize: 12, height: 1.5)),
      ]),
    );
  }
}
