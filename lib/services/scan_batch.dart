/// Combina el OCR de varios lados de un mismo medicamento.
/// Los separadores evitan asociar una etiqueta EXP al inicio de otra foto.
class ScanBatch {
  static String combineTexts(Iterable<String> textByPhoto) => textByPhoto
      .map((text) => text.trim())
      .where((text) => text.isNotEmpty)
      .join('\n\n-----\n\n');
}
