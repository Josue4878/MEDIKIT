import 'package:flutter_test/flutter_test.dart';
import 'package:medikit/services/medicine_parser.dart';
import 'package:medikit/services/ai_service.dart';
import 'package:medikit/services/scan_batch.dart';

void main(){
  test('expira el ultimo dia del mes cuando indica MM/AAAA',(){
    expect(RuleBasedMedicineExtractor.normalizeExpiry('02/2028'),'2028-02-29');
    expect(RuleBasedMedicineExtractor.normalizeExpiry('02/2027'),'2027-02-28');
  });
  test('descarta fechas imposibles',(){
    expect(RuleBasedMedicineExtractor.normalizeExpiry('32/12/2028'),'');
    expect(RuleBasedMedicineExtractor.normalizeExpiry('13/2028'),'');
  });
  test('no concatena una fecha con EXP de otra fotografia', () {
    final text = ScanBatch.combineTexts(['EXP', '08/2028']);
    expect(MediKitAI.safeExpiry(text, ''), '');
  });
  test('separa fabricacion de caducidad',(){
    expect(MediKitAI.safeExpiry('MFG 05/2025 LOT ABC EXP 12/2028',''),'2028-12-31');
    expect(MediKitAI.safeExpiry('MFG 05/2025 LOT ABC','05/2025'),'');
    expect(MediKitAI.safeExpiry('EXP 05/2028 EXP 06/2028',''),'');
    expect(MediKitAI.safeExpiry('EXP 12/08/2028', ''),'2028-08-12');
    expect(MediKitAI.safeExpiry('EXP DATE: 08/2028', ''),'2028-08-31');
    expect(MediKitAI.safeExpiry('FECHA DE VENCIMIENTO: 08/2028', ''),'2028-08-31');
  });
}
