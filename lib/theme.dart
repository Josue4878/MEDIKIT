import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MedikitPalette {
  final String id, name;
  final Color primary, dark, background, soft, accent, border;
  const MedikitPalette(this.id, this.name, this.primary, this.dark,
    this.background, this.soft, this.accent, this.border);
}

const palettes = <MedikitPalette>[
  MedikitPalette('fresh', 'Fresh & Friendly', Color(0xFF087C70),
    Color(0xFF075D54), Color(0xFFF7FAF8), Color(0xFFDDF2E8),
    Color(0xFFF2A38E), Color(0xFFDCE9E3)),
  MedikitPalette('warm', 'Warm Health', Color(0xFF326B53),
    Color(0xFF234C3A), Color(0xFFF7F6F0), Color(0xFFE4EDDF),
    Color(0xFFDF9868), Color(0xFFDCE3D8)),
  MedikitPalette('modern', 'Modern Care', Color(0xFF3066B5),
    Color(0xFF214B8A), Color(0xFFF1F5FA), Color(0xFFDEE9FA),
    Color(0xFFE7A35D), Color(0xFFDCE4EF)),
  MedikitPalette('lavender', 'Soft Lavender', Color(0xFF7656A7),
    Color(0xFF513875), Color(0xFFF8F6FC), Color(0xFFEDE5FA),
    Color(0xFFF1AF93), Color(0xFFE4DDED)),
];
final appPalette = ValueNotifier<MedikitPalette>(palettes.first);
Future<void> loadPalette() async {
  final prefs = await SharedPreferences.getInstance();
  final id = prefs.getString('medikit_palette');
  appPalette.value = palettes.firstWhere((p) => p.id == id, orElse: () => palettes.first);
}
Future<void> changePalette(MedikitPalette palette) async {
  final prefs = await SharedPreferences.getInstance();
  if (!await prefs.setString('medikit_palette', palette.id)) {
    throw StateError('Could not save palette');
  }
  appPalette.value = palette;
}
Color get pine => appPalette.value.primary;
Color get pineDark => appPalette.value.dark;
Color get canvas => appPalette.value.background;
Color get pale => appPalette.value.soft;
Color get accent => appPalette.value.accent;
Color get outline => appPalette.value.border;
const navy = Color(0xFF1B262B);
const muted = Color(0xFF61746F);
const warning = Color(0xFFAD681D);
const danger = Color(0xFFB94745);

Color textOn(Color background) =>
    background.computeLuminance() > .179 ? Colors.black : Colors.white;

ThemeData medikitTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: pine, primary: pine,
    onPrimary: textOn(pine), primaryContainer: pale, onPrimaryContainer: pineDark,
    secondary: accent, onSecondary: textOn(accent), secondaryContainer: pale,
    onSecondaryContainer: pineDark, surface: Colors.white, onSurface: navy,
    onSurfaceVariant: navy, error: danger);
  final border = OutlineInputBorder(borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: outline));
  return ThemeData(useMaterial3: true, colorScheme: scheme,
    scaffoldBackgroundColor: canvas,
    appBarTheme: AppBarTheme(backgroundColor: canvas, foregroundColor: navy,
      surfaceTintColor: Colors.transparent, centerTitle: false, elevation: 0,
      titleTextStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: navy)),
    cardTheme: CardThemeData(color: Colors.white, surfaceTintColor: Colors.transparent,
      elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: outline)), margin: EdgeInsets.zero),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: Colors.white,
      indicatorColor: pale, elevation: 0, height: 72,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
        fontSize: 11, fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
        color: states.contains(WidgetState.selected) ? pineDark : muted))),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: border, enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: pine, width: 1.8))),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: pine, foregroundColor: Colors.white, minimumSize: const Size(0, 52),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: pine, minimumSize: const Size(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), side: BorderSide(color: outline))),
    chipTheme: ChipThemeData(side: BorderSide(color: outline), selectedColor: pale,
      backgroundColor: Colors.white, checkmarkColor: pineDark,
      labelStyle: TextStyle(fontWeight: FontWeight.w600, color: pineDark)),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating,
      backgroundColor: pineDark, contentTextStyle: TextStyle(color: textOn(pineDark)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
  );
}
