import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

/// Reconocimiento OCR de etiquetas, etiquetas en espanol incluidas.
/// Se conserva la lectura original de ML Kit y se prueban variantes solo
/// cuando la lectura inicial no aporta informacion suficiente.
class MedicineOcrService {
  const MedicineOcrService();
  static const _channel = MethodChannel('medikit/mlkit_ocr');

  Future<String> recognizePhoto(String path) async {
    final all = <String>[];
    Object? failure;
    StackTrace? failureStack;
    var responded = false;
    var timedOut = false;
    var consecutiveFailures = 0;

    Future<void> read(String filePath) async {
      try {
        final text = await _read(filePath);
        responded = true;
        consecutiveFailures = 0;
        if (text.isNotEmpty) all.add(text);
      } catch (error, stack) {
        consecutiveFailures++;
        timedOut = error is TimeoutException;
        failure ??= error;
        failureStack ??= stack;
      }
    }

    await read(path);
    // No interrumpir el reconocimiento solo porque aparezcan lote y fecha:
    // la marca de la cara frontal podria seguir sin leerse correctamente.

    Directory? temporary;
    try {
      temporary = await Directory.systemTemp.createTemp('medikit_ocr_');
      final variants = await compute(_enhanceForOcr, (
        input: path, output: temporary.path, retry: all.isEmpty,
      ));
      for (final variant in variants) {
        if (timedOut || consecutiveFailures >= 2 || (variant.rotated && all.isNotEmpty)) break;
        await read(variant.path);
      }
    } catch (error) {
      debugPrint('MEDIKIT OCR: mejoras de imagen no disponibles: $error');
    } finally {
      try { await temporary?.delete(recursive: true); } catch (_) {}
    }

    if (!responded) Error.throwWithStackTrace(failure!, failureStack!);
    return _combineReadings(all);
  }

  // Los recortes del detector visual ya están preparados.
  Future<String> recognizeCrop(String path) => _read(path);

  Future<void> close() async {
    await _channel.invokeMethod<void>('close').timeout(const Duration(seconds: 3));
  }

  static Future<String> _read(String path) async {
    final text = await _channel.invokeMethod<String>('read', {'path': path})
        .timeout(const Duration(seconds: 12));
    return _normalizeCommonLabelErrors(text?.trim() ?? '');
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
List<({String path, bool rotated})> _enhanceForOcr(
  ({String input, String output, bool retry}) request,
) {
  final bytes = File(request.input).readAsBytesSync();
  var source = img.decodeImage(bytes);
  if (source == null) return [];
  source = img.bakeOrientation(source);
  if (source.width > 2600) {
    source = img.copyResize(source, width: 2600);
  }
  if (source.height > 3200) {
    source = img.copyResize(source, height: 3200);
  }
  final grayscale = img.grayscale(source);
  final enhanced = img.adjustColor(grayscale, contrast: 1.25, brightness: 1.03);
  final files = <({String path, bool rotated})>[];

  void save(img.Image image, String label, {bool rotated = false}) {
    final name = '${request.output}/$label.jpg';
    File(name).writeAsBytesSync(img.encodeJpg(image, quality: 94));
    files.add((path: name, rotated: rotated));
  }

  if (request.retry) save(source, 'upright');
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
  if (request.retry) {
    for (final angle in [90, 270, 180]) {
      save(img.copyRotate(source, angle: angle), 'rotation_$angle', rotated: true);
    }
  }
  return files;
}
