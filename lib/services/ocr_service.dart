import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;

/// Reconocimiento OCR de etiquetas, etiquetas en espanol incluidas.
/// Se conserva la lectura original de ML Kit y se prueban variantes solo
/// cuando la lectura inicial no aporta informacion suficiente.
class MedicineOcrService {
  const MedicineOcrService();

  Future<String> recognizePhoto(TextRecognizer recognizer, String path) async {
    final first = await recognizer.processImage(InputImage.fromFilePath(path));
    final original = _normalizeCommonLabelErrors(first.text.trim());
    final all = <String>[original];
    // No interrumpir el reconocimiento solo porque aparezcan lote y fecha:
    // la marca de la cara frontal podria seguir sin leerse correctamente.

    final tempFiles = <String>[];
    try {
      tempFiles.addAll(await compute(_enhanceForOcr, path));
      for (final file in tempFiles) {
        try {
          final next = await recognizer.processImage(
            InputImage.fromFilePath(file),
          );
          final candidate = _normalizeCommonLabelErrors(next.text.trim());
          if (candidate.isNotEmpty) all.add(candidate);
        } catch (error) {
          debugPrint('MEDIKIT OCR: variante omitida: $error');
        }
      }
    } catch (error) {
      debugPrint('MEDIKIT OCR: mejoras de imagen no disponibles: $error');
    } finally {
      for (final file in tempFiles) {
        try { await File(file).delete(); } catch (_) {}
      }
    }
    return _combineReadings(all);
  }

  /// Corrige solo errores comunes en marcadores, nunca numeros ni nombres.
  static String _normalizeCommonLabelErrors(String text) => text
      .replaceAll(RegExp(r'\bL0TE\b', caseSensitive: false), 'LOTE')
      .replaceAll(RegExp(r'\bEXP1RA\b', caseSensitive: false), 'EXPIRA')
      .replaceAll(RegExp(r'\bVENClMIENTO\b', caseSensitive: false), 'VENCIMIENTO')
      .replaceAll(RegExp(r'\bCADUClDAD\b', caseSensitive: false), 'CADUCIDAD');

  static String _combineReadings(List<String> readings) {
    final seen = <String>{};
    final parts = <String>[];
    for (final reading in readings) {
      final lines = <String>[];
      for (final line in reading.split(RegExp(r'[\r\n]+'))) {
        final value = line.trim();
        final identity = value.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
        if (identity.length >= 2 && seen.add(identity)) lines.add(value);
      }
      if (lines.isNotEmpty) parts.add(lines.join('\n'));
    }
    // Separa distintas pasadas: un marcador EXP de una pasada no puede
    // asociarse con una fecha que aparece en otra pasada independiente.
    return parts.join('\n\n--- OCR ---\n\n');
  }
}

/// Se ejecuta en otro isolate. Limitamos la cantidad de imagenes auxiliares
/// para reducir latencia, memoria y calentamiento del telefono.
List<String> _enhanceForOcr(String path) {
  final bytes = File(path).readAsBytesSync();
  var source = img.decodeImage(bytes);
  if (source == null) return <String>[];
  source = img.bakeOrientation(source);
  if (source.width > 2600) {
    source = img.copyResize(source, width: 2600);
  }
  if (source.height > 3200) {
    source = img.copyResize(source, height: 3200);
  }
  final grayscale = img.grayscale(source);
  final enhanced = img.adjustColor(grayscale, contrast: 1.25, brightness: 1.03);
  final files = <String>[];
  final stamp = DateTime.now().microsecondsSinceEpoch;

  void save(img.Image image, String label) {
    final name = '${Directory.systemTemp.path}/medikit_${stamp}_$label.jpg';
    File(name).writeAsBytesSync(img.encodeJpg(image, quality: 94));
    files.add(name);
  }

  // 1. Contraste para las letras de bajo contraste.
  save(enhanced, 'contrast');
  final width = source.width;
  final height = source.height;
  // 2. La marca suele ocupar la parte superior o central de la cara frontal.
  // Preservar el COLOR ayuda cuando el logotipo se pierde en escala de grises.
  if (height >= 650) {
    final h = (height * .58).round();
    save(img.copyCrop(source, x: 0, y: 0, width: width, height: h), 'front_top');
    final y = ((height - h) / 2).floor();
    save(img.copyCrop(source, x: 0, y: y, width: width, height: h), 'front_center');
    // 3. Una pasada inferior contrastada para lote y vencimiento.
    save(img.copyCrop(enhanced, x: 0, y: height-h, width: width, height: h), 'bottom');
  }
  // 4. Lecturas laterales para cajas panoramicas o texto desplazado.
  if (width >= 1200) {
    final w = (width * .64).round();
    save(img.copyCrop(source, x: 0, y: 0, width: w, height: height), 'left');
    save(img.copyCrop(source, x: width-w, y: 0, width: w, height: height), 'right');
  }
  return files;
}
