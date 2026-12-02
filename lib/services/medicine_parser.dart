import 'package_quantity.dart';

/// Interpretación heurística de texto de empaques farmacéuticos.
/// No sustituye una verificación humana ni un catálogo validado.
class ExtractedMedicine {
  final String name;
  final String strength;
  final String form;
  final int? quantity;
  final String batch;
  final String expiry;

  const ExtractedMedicine({
    this.name = '', this.strength = '', this.form = '',
    this.quantity, this.batch = '', this.expiry = '',
  });
}

/// Punto de sustitución para un futuro modelo IA (por ejemplo, TFLite).
abstract class MedicineExtractor {
  ExtractedMedicine extract(String recognizedText);
}

class RuleBasedMedicineExtractor implements MedicineExtractor {
  const RuleBasedMedicineExtractor();

  static final _strength = RegExp(
    r'\b\d+(?:[.,]\d+)?\s*(?:mg|mcg|µg|ug|g|ml|mL|UI|IU|%)'
    r'(?:\s*/\s*\d+(?:[.,]\d+)?\s*(?:mg|mcg|µg|ug|g|ml|mL))?'
    r'(?=$|[^A-Za-zÁÉÍÓÚáéíóú])',
    caseSensitive: false,
  );
  static final _form = RegExp(
    r'\b(?:tabletas?|comprimidos?|c[aá]psulas?|jarabe|soluci[oó]n|'
    r'suspensi[oó]n|gotas?|crema|ung[uü]ento|ampollas?|inyectables?|'
    r'sobres?|gel|spray|parches?|[oó]vulos?|supositorios?|'
    r'tablets?|capsules?|syrup|drops?)\b',
    caseSensitive: false,
  );
  static final _batch = RegExp(
    r'\b(?:LOT(?:E)?|BATCH|N[°ºo.]?\s*LOTE)\s*[:#.,-]?\s*([A-Z0-9][A-Z0-9-]{2,24})\b',
    caseSensitive: false,
  );
  static final _quantityForm = RegExp(
    r'\b(\d{1,4})\s*(?:tabletas?|comprimidos?|c[aá]psulas?|ampollas?|'
    r'sobres?|tablets?|capsules?)\b',
    caseSensitive: false,
  );
  static final _expiry = RegExp(
    r'\b(?:EXP(?:IRY|IRACI[OÓ]N|IRA)?|CAD(?:UCIDAD)?|VENC(?:IMIENTO)?|'
    r'VTO|FECHA\s*DE\s*(?:CADUCIDAD|VENCIMIENTO))'
    r'\s*[:#.,-]?\s*(\d{1,4}[./-]\d{1,2}(?:[./-]\d{2,4})?)',
    caseSensitive: false,
  );
  static final _noise = RegExp(
    r'\b(?:LOT|LOTE|BATCH|EXP|CAD|VENC|CONTENIDO|CANTIDAD|QTY|'
    r'REGISTRO|LABORATORIO|FABRICADO|COMPOSICION|COMPOSICIÓN|'
    r'INGREDIENTES|ADVERTENCIA|INFORMACION|INFORMACIÓN|'
    r'MANTENER|ALMACENAR|PRODUCTO|MEDICAMENTO|INDICACIONES|'
    r'CONTRAINDICACIONES|PRECAUCIONES|VENTA|DOSIS|USO|'
    r'MINISTERIO|SANITARIO|RUC|FAB|MFG)\b',
    caseSensitive: false,
  );

  @override
  ExtractedMedicine extract(String recognizedText) {
    final lines = recognizedText
      .split(RegExp(r'[\r\n]+'))
      .map((s) => s.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((s) => s.isNotEmpty)
      .toList();
    final text = lines.join('\n');
    final strength = _strength.firstMatch(text)?.group(0)?.trim() ?? '';
    final form = _form.firstMatch(text)?.group(0)?.trim() ?? '';
    final batch = _batch.firstMatch(text)?.group(1)?.trim() ?? '';
    final packageQuantity = PackageQuantity.extract(text);
    final expiryString = _expiry.firstMatch(text)?.group(1) ?? '';

    String name = '';
    for (final line in lines.take(16)) {
      if (_noise.hasMatch(line)) continue;
      var candidate = line
        .replaceAll(_strength, ' ')
        .replaceAll(_quantityForm, ' ')
        .replaceAll(_form, ' ')
        .replaceAll(RegExp(r'[^\p{L}0-9 .-]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
      candidate = candidate.replaceAll(RegExp(r'^[0-9 .-]+|[0-9 .-]+$'), '').trim();
      if (candidate.length < 4 || candidate.length > 55) continue;
      if (!RegExp(r'[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]{4}').hasMatch(candidate)) continue;
      if (RegExp(r'\d{3,}').hasMatch(candidate)) continue;
      name = candidate;
      break;
    }

    return ExtractedMedicine(
      name: name,
      strength: strength,
      form: form,
      quantity: packageQuantity,
      batch: batch,
      expiry: normalizeExpiry(expiryString),
    );
  }

  /// Fecha normalizada AAAA-MM-DD. MM/AAAA representa último día del mes.
  /// NO es posible inferir de manera confiable formatos ambiguos.
  static String normalizeExpiry(String input) {
    final value = input.trim().replaceAll(RegExp(r'[./]'), '-');
    if (value.isEmpty) return '';
    final p = value.split('-');
    int? year, month, day;
    if (p.length == 2) {
      if (p.first.length == 4) {
        year = int.tryParse(p[0]);
        month = int.tryParse(p[1]);
      } else {
        month = int.tryParse(p[0]);
        year = int.tryParse(p[1]);
      }
      if (year == null || month == null) return '';
      if (year < 100) year += 2000;
      if (year < 2000 || month < 1 || month > 12) return '';
      day = DateTime(year, month + 1, 0).day;
    } else if (p.length == 3) {
      if (p[0].length == 4) {
        year = int.tryParse(p[0]);
        month = int.tryParse(p[1]);
        day = int.tryParse(p[2]);
      } else {
        day = int.tryParse(p[0]);
        month = int.tryParse(p[1]);
        year = int.tryParse(p[2]);
      }
      if (year != null && year < 100) year += 2000;
    } else {
      return '';
    }
    if (year == null || month == null || day == null ||
        year < 2000 || month < 1 || month > 12 || day < 1 || day > 31) return '';
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) return '';
    return '${year.toString().padLeft(4, '0')}-'
        '${month.toString().padLeft(2, '0')}-'
        '${day.toString().padLeft(2, '0')}';
  }
}
