import 'package:flutter_test/flutter_test.dart';
import 'package:medikit/services/package_quantity.dart';
import 'package:medikit/services/medicine_parser.dart';

void main() {
  test('Genfar paracetamol: concentracion y 100 tabletas separados', () {
    const ocr = 'Genfar\nParacetamol\n(Acetaminofen)\n500 mg\n'
        'Via oral - 100 Tabletas\nAnalgesico - Antipiretico\n'
        'MEDICAMENTO GENERICO';
    final med = const RuleBasedMedicineExtractor().extract(ocr);
    expect(med.strength.toLowerCase(), '500 mg');
    expect(med.quantity, 100);
  });
  test('caja 100 prevalece sobre blister de 10 de otra cara', () {
    expect(PackageQuantity.extract(
      'Paracetamol 500 mg\nCAJA CON 100 TABLETAS\n\n-----\n\n'
      'BLISTER DE 10 TABLETAS'), 100);
  });
  test('instrucciones de administracion no son unidades del envase', () {
    expect(PackageQuantity.extract('DOSIS: tomar 1 tableta cada 8 horas'), isNull);
    expect(PackageQuantity.extract('Paracetamol 500 mg'), isNull);
    expect(PackageQuantity.extract('100 mg / 5 ml'), isNull);
  });
  test('reconoce textos usuales en cajas ecuatorianas', () {
    expect(PackageQuantity.extract('20 capsulas'), 20);
    expect(PackageQuantity.extract('CONTENIDO: 30'), 30);
    expect(PackageQuantity.extract('CAJA X 50 COMPRIMIDOS'), 50);
    expect(PackageQuantity.extract('Via oral - I00 TabIetas'), 100);
    expect(PackageQuantity.extract('100\nTabletas'), 100);
  });
  test('cuando no consta la cantidad se solicita al usuario', () {
    final med = const RuleBasedMedicineExtractor().extract(
        'Ibuprofeno\n400 mg\nRegistro Sanitario Ecuador');
    expect(med.quantity, isNull);
  });
}
