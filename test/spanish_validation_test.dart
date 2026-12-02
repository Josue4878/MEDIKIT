import 'package:flutter_test/flutter_test.dart';
import 'package:medikit/services/spanish_validation.dart';

void main() {
  test('caducidades numericas de Ecuador', () {
    expect(SpanishExpiry.fromOcr('LOTE AZ19\nF. VENC: 08/2028'), '2028-08-31');
    expect(SpanishExpiry.fromOcr('MFG 03/2026\nVENCE: 31/12/2028'), '2028-12-31');
    expect(SpanishExpiry.fromOcr('EXP 2028-09-15'), '2028-09-15');
  });
  test('caducidades con nombres de meses espanoles', () {
    expect(SpanishExpiry.fromOcr('FECHA DE VENCIMIENTO: FEB 2028'), '2028-02-29');
    expect(SpanishExpiry.fromOcr('VENCE 30 NOV 2029'), '2029-11-30');
    expect(SpanishExpiry.fromOcr('CADUCIDAD: SEPTIEMBRE 2028'), '2028-09-30');
  });
  test('rechaza fechas de fabricacion y datos ambiguos', () {
    expect(SpanishExpiry.fromOcr('FAB 08/2028'), '');
    expect(SpanishExpiry.fromOcr('EXP 13/2028'), '');
    expect(SpanishExpiry.fromOcr('EXP 02/2027\nEXP 03/2027'), '');
    expect(SpanishExpiry.fromOcr('EXP\n-----\n08/2028'), '');
  });
  test('el modelo debe basarse en texto realmente observado', () {
    expect(SpanishExpiry.evidence('amoxicilina', 'AMOXICILINA 500 mg'), 'amoxicilina');
    expect(SpanishExpiry.evidence('ibuprofeno', 'AMOXICILINA 500 mg'), '');
  });
}
