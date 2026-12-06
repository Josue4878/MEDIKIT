import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medikit/features/family_profiles.dart';
import 'package:medikit/models/family_profile.dart';
import 'package:medikit/theme.dart';

double contrast(Color foreground, Color background) {
  final foregroundLuminance = foreground.computeLuminance();
  final backgroundLuminance = background.computeLuminance();
  return (math.max(foregroundLuminance, backgroundLuminance) + .05) /
      (math.min(foregroundLuminance, backgroundLuminance) + .05);
}

void main() {
  tearDown(() => appPalette.value = palettes.first);

  for (final palette in palettes) {
    testWidgets('los filtros son legibles en ${palette.name}', (tester) async {
      appPalette.value = palette;
      await tester.pumpWidget(MaterialApp(
        theme: medikitTheme(),
        home: Scaffold(body: Wrap(children: [
          ChoiceChip(label: const Text('Todos'), selected: true, onSelected: (_) {}),
          ChoiceChip(label: const Text('Stock bajo'), selected: false, onSelected: (_) {}),
        ])),
      ));

      final selected = DefaultTextStyle.of(tester.element(find.text('Todos'))).style.color!;
      final unselected = DefaultTextStyle.of(tester.element(find.text('Stock bajo'))).style.color!;
      expect(contrast(selected, palette.soft), greaterThanOrEqualTo(4.5));
      expect(contrast(unselected, Colors.white), greaterThanOrEqualTo(4.5));
      expect(profileAccent(FamilyProfile.personal), palette.primary);
      expect(profileAccent(const FamilyProfile(id: 'family', name: 'Familia', color: 0xFFB85D78)),
          const Color(0xFFB85D78));
    });
  }
}
