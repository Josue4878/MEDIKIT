import 'package:flutter_test/flutter_test.dart';
import 'package:medikit/services/scan_batch.dart';
import 'package:medikit/services/spanish_validation.dart';

void main() {
  test('no cruza marcador de una foto con fecha de otra', () {
    final text = ScanBatch.combineTexts(['LOTE B77\nEXP', '08/2028']);
    expect(SpanishExpiry.fromOcr(text), isEmpty);
  });
  test('conserva una unica caducidad explicita en varias fotos', () {
    final text = ScanBatch.combineTexts([
      'AMOXICILINA 500 mg',
      'LOTE B77\nVENCE: 08/2028',
      'EXP 08/2028',
    ]);
    expect(SpanishExpiry.fromOcr(text), '2028-08-31');
  });
  test('no acepta dos caducidades explicitas contradictorias', () {
    final text = ScanBatch.combineTexts(['EXP 08/2028', 'EXP 09/2028']);
    expect(SpanishExpiry.fromOcr(text), isEmpty);
  });
}
