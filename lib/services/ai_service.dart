import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import 'catalog_service.dart';
import '../l10n.dart';
import 'medicine_parser.dart';
import 'spanish_validation.dart';

class AIResult {
  final ExtractedMedicine medicine;
  final String engine;
  final String? warning;
  final List<CatalogMatch> catalogMatches;
  final bool visualTried;
  final String originalOcr;
  const AIResult({required this.medicine, required this.engine,
    required this.warning, required this.catalogMatches,
    required this.visualTried, required this.originalOcr});
}

class MediKitAI {
  final CatalogService catalog;
  Interpreter? _ner;
  Interpreter? _visual;
  Map<String, int> _vocab = {};
  List<String> _labels = [];
  String? loadWarning;
  bool get nerReady => _ner != null;
  bool get visualReady => _visual != null;
  MediKitAI(this.catalog);

  Future<void> load() async {
    try {
      final raw = await rootBundle.loadString('assets/models/vocab_chars.json');
      _vocab = (jsonDecode(raw) as Map<String, dynamic>).map(
        (key, value) => MapEntry(key, (value as num).toInt()));
      _labels = (jsonDecode(await rootBundle.loadString(
        'assets/models/etiquetas_bio.json')) as List).map((e) => '$e').toList();
      _ner = await Interpreter.fromAsset('assets/models/medikit_ner.tflite',
          options: InterpreterOptions()..threads = 2);
      if (_ner!.getInputTensor(0).shape.join(',') != '1,320' ||
          _ner!.getOutputTensor(0).shape.join(',') != '1,320,13') {
        throw StateError('Dimensiones NER incompatibles');
      }
    } catch (e) {
      loadWarning = 'No se pudo iniciar el extractor IA: $e';
      _ner?.close(); _ner = null;
    }
    try {
      _visual = await Interpreter.fromAsset(
        'assets/models/medikit_fecha_detector.tflite',
        options: InterpreterOptions()..threads = 2);
      if (_visual!.getInputTensor(0).shape.join(',') != '1,320,320,3' ||
          _visual!.getOutputTensor(0).shape.join(',') != '1,80,80,3') {
        throw StateError('Dimensiones de detector visual incompatibles');
      }
    } catch (e) {
      loadWarning = '${loadWarning ?? ''}\nDetector visual no disponible: $e';
      _visual?.close(); _visual = null;
    }
  }

  void dispose() { _ner?.close(); _visual?.close(); }

  // Las etiquetas corresponden a caracteres Unicode y padding a 320.
  // OCR latino usualmente ya utiliza caracteres compatibles con NFKC.
  static String compatibleText(String input) {
    final out = StringBuffer();
    for (final code in input.runes) {
      if (code >= 0xFF01 && code <= 0xFF5E) {
        out.writeCharCode(code - 0xFEE0);
      } else if (code == 0x00A0) {
        out.write(' ');
      } else {
        out.writeCharCode(code);
      }
    }
    return out.toString().replaceAll('\r\n', '\n');
  }

  Map<String, String> _predict(String text) {
    if (_ner == null || _labels.length != 13) return {};
    final chars = compatibleText(text).runes
        .map((r) => String.fromCharCode(r)).toList();
    final count = math.min(chars.length, 5000);
    final votes = List.generate(count, (_) => List<double>.filled(13, 0.0));
    for (var start = 0; start < count; start += 160) {
      final ids = List<int>.filled(320, 0);
      final actual = math.min(320, count - start);
      for (var i = 0; i < actual; i++) { ids[i] = _vocab[chars[start + i]] ?? 1; }
      final out = [List.generate(320, (_) => List<double>.filled(13, 0.0))];
      _ner!.run([ids], out);
      for (var i = 0; i < actual; i++) {
        // Pondera más la parte central y evita uniones de ventana inestables.
        final w = .45 + .55 * (1 - ((i - 159.5).abs() / 160));
        for (var k = 0; k < 13; k++) {
          votes[start + i][k] += out[0][i][k] * w;
        }
      }
      if (start + actual >= count) break;
    }
    final spans = <String, List<_Span>>{};
    String? active;
    var start = 0;
    var confidence = 0.0;
    void flush(int end) {
      if (active != null && end > start) {
        final value = chars.sublist(start, end).join().trim();
        if (value.isNotEmpty) {
          spans.putIfAbsent(active!, () => []).add(_Span(value, confidence / (end-start)));
        }
      }
      active = null; confidence = 0.0;
    }
    for (var i = 0; i < count; i++) {
      var best = 0;
      for (var k = 1; k < 13; k++) {
        if (votes[i][k] > votes[i][best]) best = k;
      }
      final label = _labels[best];
      final current = label == 'O' ? null : label.substring(2);
      if (current == null) { flush(i); continue; }
      if (active != current || label.startsWith('B-')) {
        flush(i); active = current; start = i;
      }
      confidence += votes[i][best];
    }
    flush(count);
    final map = <String, String>{};
    for (final entry in spans.entries) {
      entry.value.sort((a,b) => b.confidence.compareTo(a.confidence));
      map[entry.key] = entry.value.first.value;
    }
    return map;
  }

  // Se aceptan solo fechas cercanas a un marcador de caducidad en la misma
  // foto y que pasen las reglas de calendario. La IA nunca inventa fechas.
  static String safeExpiry(String text, String predicted) =>
      SpanishExpiry.fromOcr(text);

  Future<AIResult> analyze(String ocr, {String? imagePath,
      List<String> imagePaths = const []}) async {
    var combined = ocr;
    var visualTried = false;
    String? visualNote;
    final sources = imagePaths.isNotEmpty ? imagePaths
        : (imagePath == null ? const <String>[] : <String>[imagePath]);
    if (sources.isNotEmpty && _visual != null && SpanishExpiry.fromOcr(ocr).isEmpty) {
      visualTried = true;
      final rec = TextRecognizer(script: TextRecognitionScript.latin);
      try {
        // Cada fotografía mantiene su propio contexto para las etiquetas EXP/FAB.
        for (final source in sources) {
          final crops = await _dateCrops(source);
          for (final crop in crops.take(3)) {
            try {
              final more = (await rec.processImage(
                InputImage.fromFilePath(crop.path))).text.trim();
              if (more.isNotEmpty) combined += '\n\n-----\n\n$more';
            } finally {
              try { await crop.delete(); } catch (_) {}
            }
          }
        }
      } catch (e) {
        visualNote = '${t('visual_error')} $e';
      } finally { await rec.close(); }
    }
    final rules = const RuleBasedMedicineExtractor().extract(combined);
    var map = <String,String>{};
    try { map = _predict(combined); } catch (e) { visualNote = '${t('text_error')} $e'; }
    // Nombre: primero contrastar con evidencia literal o aproximada (errores
    // pequenos de OCR) en los nombres del catalogo, especialmente ARCSA.
    // El NER entrenado en ejemplos sinteticos es solo un candidato auxiliar.
    final evidence = catalog.namesFromOcr(combined);
    final leading = evidence.isEmpty ? null : evidence.first;
    final second = evidence.length > 1 ? evidence[1] : null;
    final conflicting = leading != null && second != null &&
        (leading.score - second.score).abs() < .015 &&
        !CatalogService.norm(leading.observedName)
            .contains(CatalogService.norm(second.observedName)) &&
        !CatalogService.norm(second.observedName)
            .contains(CatalogService.norm(leading.observedName));
    final aiName = SpanishExpiry.evidence(map['DRUG_NAME'] ?? '', combined);
    final candidateName = aiName.trim();
    final frontLines = combined.split(RegExp(r'\n\s*-----\s*\n')).first
        .split(RegExp(r'[\r\n]+')).take(12).join(' ');
    final isPlausibleAiName = candidateName.length >= 5 &&
        candidateName.length <= 52 &&
        CatalogService.norm(frontLines)
            .contains(CatalogService.norm(candidateName)) &&
        !RegExp(r'\b(?:LOTE|LOT|EXP|LABORATORIO|REGISTRO|COMPOSICION|'
            r'COMPOSICIÓN|PRINCIPIO|ACTIVO|CADUCIDAD|VENCIMIENTO|FABRICADO)\b',
            caseSensitive: false).hasMatch(candidateName) &&
        !RegExp(r'\d{3,}').hasMatch(candidateName);
    final recognizedCatalogName = leading != null &&
        !conflicting && leading.score >= (leading.approximate ? .80 : .86);
    // Si un nombre no tiene respaldo suficiente, dejarlo para confirmacion
    // en lugar de convertir una linea arbitraria en un medicamento.
    final name = recognizedCatalogName
        ? leading.observedName
        : (isPlausibleAiName ? candidateName : '');
    final strength = SpanishExpiry.evidence(map['STRENGTH'] ?? '', combined);
    final form = SpanishExpiry.evidence(map['DOSAGE_FORM'] ?? '', combined);
    // No aceptar un numero aislado predicho por NER como unidades del envase.
    // La cantidad necesita una etiqueta o unidad explicita en el OCR.
    final expiry = safeExpiry(combined, map['EXPIRY'] ?? '');
    final batch = SpanishExpiry.evidence(map['BATCH'] ?? '', combined);
    final result = ExtractedMedicine(
      name: name,
      strength: rules.strength.isNotEmpty ? rules.strength : strength,
      form: rules.form.isNotEmpty ? rules.form : form,
      quantity: rules.quantity,
      batch: rules.batch.isNotEmpty ? rules.batch : batch,
      expiry: expiry,
    );
    final catalogMatches = <CatalogMatch>[];
    final matchedNames = <String>{};
    for (final item in evidence) {
      if (matchedNames.add(CatalogService.norm(item.catalog.name))) {
        catalogMatches.add(item.catalog);
      }
    }
    if (result.name.isNotEmpty) {
      for (final item in catalog.search(result.name, limit: 5)) {
        if (matchedNames.add(CatalogService.norm(item.name))) {
          catalogMatches.add(item);
        }
      }
    }
    final notes = <String>[];
    if (result.name.isEmpty) {
      notes.add(t('name_not_found'));
    } else if (!recognizedCatalogName || (evidence.isNotEmpty && evidence.first.approximate)) {
      notes.add(t('name_verify'));
    }
    if (conflicting) {
      notes.add(t('name_conflict'));
    }
    if (expiry.isEmpty) notes.add(t('expiry_uncertain'));
    if (visualNote != null) notes.add(visualNote);
    return AIResult(medicine: result, engine: nerReady ? 'TFLite + reglas' : 'Solo reglas',
      warning: notes.isEmpty ? null : notes.join('\n'), catalogMatches: catalogMatches,
      visualTried: visualTried, originalOcr: combined);
  }

  // Detector: máscaras de fechas, NO clasifica una fecha como caducidad.
  Future<List<File>> _dateCrops(String path) async {
    final raw = img.decodeImage(await File(path).readAsBytes());
    if (raw == null || _visual == null) return [];
    final source = img.bakeOrientation(raw);
    const target = 320;
    final ratio = math.min(target/source.width, target/source.height);
    final rw = math.max(1, (source.width * ratio).round());
    final rh = math.max(1, (source.height * ratio).round());
    final dx = ((target-rw)/2).floor();
    final dy = ((target-rh)/2).floor();
    final resized = img.copyResize(source, width: rw, height: rh);
    final canvas = img.Image(width: target, height: target);
    img.fill(canvas, color: img.ColorRgb8(114,114,114));
    img.compositeImage(canvas, resized, dstX: dx, dstY: dy);
    final input = [List.generate(target, (y) => List.generate(target, (x) {
      final p = canvas.getPixel(x,y);
      return [p.r.toDouble(),p.g.toDouble(),p.b.toDouble()];
    }))];
    final output = [List.generate(80, (_) => List.generate(80,
      (_) => List<double>.filled(3, 0.0)))];
    _visual!.run(input, output);
    final mask = List.generate(80, (y) => List.generate(80, (x) => output[0][y][x][0] >= .35));
    final visited = List.generate(80, (_) => List<bool>.filled(80,false));
    final boxes = <_Box>[];
    for(var y=0;y<80;y++) for(var x=0;x<80;x++) {
      if (!mask[y][x] || visited[y][x]) continue;
      final queue = <int>[y*80+x]; visited[y][x]=true;
      var head=0, size=0, minX=x,maxX=x,minY=y,maxY=y;
      while(head<queue.length) {
        final p=queue[head++], px=p%80,py=p~/80;size++;
        minX=math.min(minX,px);maxX=math.max(maxX,px);
        minY=math.min(minY,py);maxY=math.max(maxY,py);
        for(final adj in [[px-1,py],[px+1,py],[px,py-1],[px,py+1]]) {
          final nx=adj[0], ny=adj[1];
          if(nx>=0 && nx<80 && ny>=0 && ny<80 && mask[ny][nx] && !visited[ny][nx]) {
            visited[ny][nx]=true; queue.add(ny*80+nx);
          }
        }
      }
      if (size>=6) boxes.add(_Box(minX,minY,maxX,maxY,size));
    }
    boxes.sort((a,b)=>b.area.compareTo(a.area));
    final files=<File>[];
    for(final box in boxes.take(3)) {
      final x0=(((box.x0*4-dx)/ratio)-18).floor().clamp(0,source.width-1).toInt();
      final y0=(((box.y0*4-dy)/ratio)-18).floor().clamp(0,source.height-1).toInt();
      final x1=((((box.x1+1)*4-dx)/ratio)+18).ceil().clamp(1,source.width).toInt();
      final y1=((((box.y1+1)*4-dy)/ratio)+18).ceil().clamp(1,source.height).toInt();
      if(x1<=x0 || y1<=y0) continue;
      final crop=img.copyCrop(source,x:x0,y:y0,width:x1-x0,height:y1-y0);
      final file=File('${Directory.systemTemp.path}/medikit_${DateTime.now().microsecondsSinceEpoch}_${files.length}.jpg');
      await file.writeAsBytes(img.encodeJpg(crop,quality:94));
      files.add(file);
    }
    return files;
  }
}
class _Span { final String value; final double confidence; _Span(this.value,this.confidence); }
class _Box {final int x0,y0,x1,y1,area;_Box(this.x0,this.y0,this.x1,this.y1,this.area);}
