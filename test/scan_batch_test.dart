import 'package:flutter_test/flutter_test.dart';
import 'package:medikit/services/scan_batch.dart';

void main() {
  test('combina OCR de varios lados y omite fotos sin texto', () {
    final combined = ScanBatch.combineTexts([
      'AMOXICILINA 500 mg', '', 'EXP 08/2028', ' LOTE A1254 ',
    ]);
    expect(combined, contains('AMOXICILINA 500 mg'));
    expect(combined, contains('EXP 08/2028'));
    expect(combined, contains('LOTE A1254'));
    expect(combined.split('-----').length, 3);
  });
  test('no permite que EXP de una foto se asocie con fecha de otra', () {
    expect(ScanBatch.combineTexts(['EXP', '08/2028']), 'EXP\n\n-----\n\n08/2028');
  });
}
