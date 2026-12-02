/// Busca el número de unidades declarado en el empaque, no la dosis.
/// No cuenta comprimidos visibles en fotografías; requiere texto OCR.
/// Si falta evidencia explícita, devuelve null para revisión humana.
class PackageQuantity {
  const PackageQuantity._();

  // Permite errores OCR comunes sólo dentro de un número que está seguido por
  // una unidad farmacéutica. Ej.: «I00 TabIetas» -> «100 tabletas».
  static final RegExp _numberWithUnit = RegExp(
    r'\b([0-9OolIi]{1,4})[ \t\r\n\-]{0,8}(?:\(?[ \t]*)?'
    r'(?:tab(?:l|i|1)etas?|tabs?\.?|comprimidos?|comp\.?|'
    r'c[aá]psulas?|caps?\.?|capletas?|grageas?|'
    r'ampollas?|amp\.?|sobres?|unidades?|unds?\.?|uds?\.?|'
    r'viales?|supositorios?|[oó]vulos?|parches?|bl[ií]steres?)\b',
    caseSensitive: false,
  );

  // Etiquetas de cantidad sin unidad. No admite 500 mg, ml, etc.
  static final RegExp _quantityLabel = RegExp(
    r'\b(?:CONTENIDO(?:\s+NETO)?|CANTIDAD|QTY|'
    r'N[ÚU]M(?:ERO)?\.?\s+DE\s+UNIDADES)\s*[:=#\-]?\s*'
    r'([0-9OolIi]{1,4})\b(?!\s*(?:mg|mcg|µg|g|ml|l|ui|iu|%|mg/ml)\b)',
    caseSensitive: false,
  );

  static final RegExp _packageContext = RegExp(
    r'\b(?:CAJA|ENVASE|EMPAQUE|PACK|PAQUETE|CONTENIDO|CANTIDAD|'
    r'PRESENTACI[OÓ]N|FRASCO\s+CON|CONTIENE|QTY)\b',
    caseSensitive: false,
  );
  static final RegExp _doseContext = RegExp(
    r'\b(?:TOMAR|TOME|ADMINISTRAR|DOSIS|CADA|INGERIR|'
    r'CONSUMIR|APLICAR|UNA\s+VEZ|DOS\s+VECES)\b',
    caseSensitive: false,
  );
  static final RegExp _blisterContext = RegExp(
    r'\b(?:BL[IÍ]STER|BLISTER|TIRA)\b', caseSensitive: false,
  );

  static int? _parseNumber(String raw) {
    final normalized = raw.toUpperCase()
        .replaceAll('O', '0').replaceAll('I', '1').replaceAll('L', '1');
    final value = int.tryParse(normalized);
    return value != null && value >= 1 && value <= 5000 ? value : null;
  }

  static int? extract(String ocr) {
    final blocks = ocr.split(RegExp(r'\n\s*-----\s*\n'));
    int? best;
    var bestScore = -10000;
    var bestOffset = 1 << 30;

    void consider(int? value, int score, int offset) {
      if (value == null) return;
      // En un empate, prioriza el dato que aparece antes en el OCR.
      if (score > bestScore || (score == bestScore && offset < bestOffset)) {
        best = value;
        bestScore = score;
        bestOffset = offset;
      }
    }

    for (var photo = 0; photo < blocks.length; photo++) {
      final text = blocks[photo];
      final photoBonus = photo == 0 ? 12 : 0;
      for (final m in _numberWithUnit.allMatches(text)) {
        final value = _parseNumber(m.group(1) ?? '');
        final prefix = text.substring(m.start > 70 ? m.start - 70 : 0, m.start);
        final currentLine = prefix.split(RegExp(r'[\r\n]')).last;
        final package = _packageContext.hasMatch(currentLine);
        // «Tomar 1 tableta» es una instrucción, NO la cantidad en la caja.
        if (_doseContext.hasMatch(currentLine) && !package) continue;
        // «Blíster de 10» no representa necesariamente el contenido de la caja.
        if (_blisterContext.hasMatch(currentLine) && !package) continue;
        final score = 40 + photoBonus + (package ? 65 : 0);
        consider(value, score, photo * 100000 + m.start);
      }
      for (final m in _quantityLabel.allMatches(text)) {
        consider(_parseNumber(m.group(1) ?? ''), 70 + photoBonus,
            photo * 100000 + m.start);
      }
    }
    return best;
  }
}
