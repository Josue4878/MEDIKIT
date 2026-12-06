import 'package:flutter_test/flutter_test.dart';
import 'package:medikit/services/catalog_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('carga una sola vez el índice real en segundo plano', () async {
    final packagedCatalog = CatalogService();
    final loading = packagedCatalog.load();
    expect(packagedCatalog.load(), same(loading));
    await loading;

    expect(packagedCatalog.error, isNull);
    expect(packagedCatalog.loaded, isTrue);
    expect(packagedCatalog.length, greaterThan(1000));
    final matches = packagedCatalog.namesFromOcr('AMOXICILINA\n500 mg');
    expect(matches.map((match) => match.observedName), contains('AMOXICILINA'));
  });

  late CatalogService catalog;
  setUp(() {
    catalog = CatalogService.forTesting([
      ['DOLOTAMOL 160 mg/5mL JARABE', 'Paracetamol 160 mg/5mL',
        'JARABE', 'ARCSA_ECUADOR', 'dolotamol'],
      ['PARACETAMOL 500 MG TABLETAS', 'Paracetamol 500 mg',
        'TABLETAS', 'ARCSA_ECUADOR', 'paracetamol 500 mg tabletas'],
      ['AMOXICILINA 500 mg CAPSULAS', 'Amoxicilina 500 mg',
        'CAPSULAS', 'ARCSA_ECUADOR', 'amoxicilina 500 mg capsulas'],
      ['ZYMARAN SOLUCION OFTALMICA', 'Gatifloxacina 0.3%',
        'SOLUCION OFTALMICA', 'ARCSA_ECUADOR', 'zymaran'],
    ]);
  });

  test('elige la marca de la primera foto y descarta principio activo', () {
    const ocr = '''DOLOTAMOL
160 mg/5mL
JARABE
-----
COMPOSICION: PARACETAMOL 160 mg/5mL
LOTE: A234
EXP 08/2028''';
    final matches = catalog.namesFromOcr(ocr);
    expect(matches, isNotEmpty);
    expect(matches.first.observedName, 'DOLOTAMOL');
    expect(matches.first.score, greaterThanOrEqualTo(.86));
  });

  test('reconoce variantes de OCR de una letra', () {
    final result = catalog.namesFromOcr('DOL0TAMOL\n160 mg/5mL');
    expect(result, isNotEmpty);
    expect(result.first.observedName, 'DOLOTAMOL');
    expect(result.first.approximate, true);
  });

  test('puede separar nombre y concentracion del catalogo', () {
    final found = catalog.namesFromOcr('AMOXICILINA\n500 mg\nCAPSULAS');
    expect(found, isNotEmpty);
    expect(found.first.observedName, 'AMOXICILINA');
  });

  test('no utiliza un ingrediente en un bloque de composicion como marca', () {
    final found = catalog.namesFromOcr('COMPOSICION: PARACETAMOL 500 mg\n'
      'REGISTRO SANITARIO 12345');
    expect(found, isEmpty);
  });

  test('la coincidencia aproximada no inventa nombres de textos ajenos', () {
    final found = catalog.namesFromOcr('LOTE 1234\nFABRICADO POR ABC\n'
      'FECHA DE VENCIMIENTO 08/2028');
    expect(found, isEmpty);
  });
}
