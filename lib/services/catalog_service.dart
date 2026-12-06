import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class CatalogMatch {
  final String name, strength, form, source;
  final double score;
  const CatalogMatch(this.name, this.strength, this.form, this.source, this.score);
}

/// Coincidencia apoyada por letras presentes en el OCR. No es una prueba de
/// identidad ni de autenticidad del producto.
class NameEvidence {
  final String observedName;
  final CatalogMatch catalog;
  final double score;
  final bool approximate;
  final String line;
  const NameEvidence(this.observedName, this.catalog, this.score,
      this.approximate, this.line);
}

class _IndexedAlias {
  final List<dynamic> row;
  final String normalized;
  final int tokenCount;
  const _IndexedAlias(this.row, this.normalized, this.tokenCount);
}

class CatalogService {
  List<List<dynamic>> _rows = [];
  Map<String, _IndexedAlias> _exact = {};
  Map<String, List<_IndexedAlias>> _firstPrefix = {};
  Future<void>? _loading;
  bool loaded = false;
  String? error;
  int get length => _rows.length;

  CatalogService();

  /// Facilita probar el reconocimiento sin cargar 100.000 registros en tests.
  CatalogService.forTesting(List<List<dynamic>> rows) : this._fromRows(rows);

  CatalogService._fromRows(List<List<dynamic>> rows) {
    _index(rows);
    loaded = true;
  }

  Future<void> load() {
    if (loaded) return Future<void>.value();
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  static CatalogService _decodeIndex(Uint8List bytes) {
    final decoded = jsonDecode(utf8.decode(gzip.decode(bytes))) as List;
    return CatalogService._fromRows(decoded.cast<List<dynamic>>());
  }

  Future<void> _load() async {
    try {
      final bytes = await rootBundle.load('assets/catalog/catalog_index.json.gz');
      final index = await compute(
        _decodeIndex,
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      _rows = index._rows;
      _exact = index._exact;
      _firstPrefix = index._firstPrefix;
      loaded = true;
      error = null;
    } catch (e) {
      error = '$e';
    }
  }

  void _index(List<List<dynamic>> rows) {
    _rows..clear()..addAll(rows);
    _exact.clear();
    _firstPrefix.clear();
    for (final row in _rows) {
      if (row.length < 5) continue;
      final fullName = '${row[0]}';
      final aliases = <String>{
        norm('${row[4]}'),
        norm(fullName),
      };
      // Las marcas como "DOLOR OUT (Ibuprofeno 2%)" llevan su nombre real
      // antes de la descripcion entre parentesis.
      final bracket = fullName.indexOf('(');
      if (bracket >= 5) aliases.add(norm(fullName.substring(0, bracket)));
      // En los registros locales, el nombre suele incluir concentracion y
      // forma ("AMOXICILINA 500 mg CAPSULAS"). Indexar ademas el nombre sin
      // esos sufijos hace que una cara que solo dice AMOXICILINA coincida.
      for (final value in List<String>.of(aliases)) {
        final stem = value.split(RegExp(
            r'\s+(?=\d{2,}(?:\s|$)|\d+(?:\s)*(?:mg|mcg|ml|g)\b|'
            r'tabletas?\b|comprimidos?\b|capsulas?\b|jarabe\b|'
            r'crema\b|suspension\b|solucion\b|gotas?\b)')).first.trim();
        if (stem.length >= 5 && stem != value) aliases.add(stem);
      }
      for (final alias in aliases) {
        if (alias.length < 5 || alias.length > 85 || !_hasNameWord(alias)) {
          continue;
        }
        final entry = _IndexedAlias(row, alias, alias.split(' ').length);
        if (row[3] == 'ARCSA_ECUADOR' || !_exact.containsKey(alias)) {
          _exact[alias] = entry;
        }
      }
    }
    // Construir un indice compacto solo con los alias finales, sin duplicados.
    for (final entry in _exact.values) {
      final first = entry.normalized.split(' ').first;
      if (first.length >= 5 && entry.tokenCount <= 6) {
        _firstPrefix.putIfAbsent(first.substring(0, 3), () => []).add(entry);
      }
    }
  }

  static String norm(String value) {
    var s = value.toLowerCase();
    const a = 'áàäâãéèëêíìïîóòöôõúùüûñ';
    const b = 'aaaaaeeeeiiiiooooouuuun';
    for (var i = 0; i < a.length; i++) {
      s = s.replaceAll(a[i], b[i]);
    }
    return s.replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static bool _hasNameWord(String s) =>
      RegExp(r'[a-z]{4,}').hasMatch(s);

  // Palabras auxiliares que pueden confundirse con una marca, especialmente
  // cuando el OCR lee el reverso de una caja antes que su cara principal.
  static final _blockedLine = RegExp(
    r'\b(?:composicion|principios? activos?|ingredientes?|excipientes?|'
    r'laboratorios?|fabricado|manufacturado|registro sanitario|notificacion'
    r' sanitaria|advertencias?|contraindicaciones?|indicaciones|'
    r'almacenamiento|conservar|mantener|importado|distribuido|'
    r'numero de lote|fecha de vencimiento|fecha de elaboracion|'
    r'fecha de fabricacion|codigo de barras|formula cualitativa|'
    r'dosificacion|posologia|precauciones|cada tableta|cada capsula|'
    r'cada 5 ml|uso exclusivo)\b',
  );
  static final _nameLabel = RegExp(
    r'^(?:nombre comercial|marca|nombre del (?:medicamento|producto)|'
    r'denominacion comercial)\s*(?:de|del)?\s*',
  );
  static final _label = RegExp(
    r'\b(?:exp|vence|vencimiento|caducidad|lote|batch|registro|'
    r'ruc|mfg|fabricacion)\b',
  );

  /// Elige candidatos observados en una o varias fotos. Da prioridad a marcas
  /// en la cara frontal y a los nombres con etiqueta explícita.
  /// La tolerancia de OCR solo admite 1-2 ediciones, no semejanza semántica.
  List<NameEvidence> namesFromOcr(String text, {int limit = 5}) {
    if (!loaded || text.trim().isEmpty) return [];
    final best = <String, NameEvidence>{};
    var photo = 0;
    var lineIndex = 0;
    final rawLines = text.split(RegExp(r'[\r\n]+')).take(240);
    final prepared = <({String value, int photo, int index})>[];
    for (final raw in rawLines) {
      final value = raw.trim();
      if (value == '-----') { photo++; lineIndex = 0; continue; }
      if (value == '--- OCR ---') { lineIndex = 0; continue; }
      if (value.isEmpty) continue;
      prepared.add((value: value, photo: photo, index: lineIndex++));
    }

    // Para nombres partidos en dos renglones, como "DOLO" / "TAMOL".
    final withAdjacent = List<({String value, int photo, int index})>.of(prepared);
    for (var i = 0; i + 1 < prepared.length; i++) {
      final a = prepared[i], b = prepared[i + 1];
      final aa = norm(a.value), bb = norm(b.value);
      if (a.photo == b.photo && b.index == a.index + 1 &&
          aa.length >= 3 && aa.length <= 15 &&
          bb.length >= 3 && bb.length <= 15 &&
          RegExp(r'^[a-z ]+$').hasMatch(aa) &&
          RegExp(r'^[a-z ]+$').hasMatch(bb)) {
        withAdjacent.add((value: '${a.value} ${b.value}',
            photo: a.photo, index: a.index));
      }
    }

    void record(_IndexedAlias alias, String phrase, String line,
        int photo, int index, {required bool approximate,
        required bool labeled}) {
      final source = '${alias.row[3]}';
      final cleanPhrase = norm(phrase);
      if (!_hasNameWord(cleanPhrase)) return;
      if (RegExp(r'\d{3,}').hasMatch(cleanPhrase)) return;
      final isLocal = source == 'ARCSA_ECUADOR';
      var score = approximate ? .70 : .88;
      if (isLocal) score += .035;
      if (labeled) score += .075;
      if (index <= 3) score += .055;
      else if (index <= 8) score += .025;
      if (photo == 0) score += .025;
      if (line.length > 80) score -= .025;
      if (cleanPhrase.length < 7) score -= .035;
      // Un candidato con evidencia incompleta no puede alcanzar confianza alta.
      score = score.clamp(0.0, approximate ? .89 : .99).toDouble();
      final result = NameEvidence(
        alias.normalized.toUpperCase(),
        CatalogMatch('${alias.row[0]}', '${alias.row[1]}',
            '${alias.row[2]}', source, score),
        score, approximate, line,
      );
      final previous = best[alias.normalized];
      if (previous == null || previous.score < score) {
        best[alias.normalized] = result;
      }
    }

    for (final item in withAdjacent) {
      final normalized = norm(item.value);
      if (normalized.length < 5 || normalized.length > 180) continue;
      if (_blockedLine.hasMatch(normalized) ||
          (normalized.length > 70 && _label.hasMatch(normalized))) {
        continue;
      }
      final labeled = _nameLabel.hasMatch(normalized);
      final cleaned = normalized.replaceFirst(_nameLabel, '').trim();
      final words = cleaned.split(' ').where((e) => e.isNotEmpty).toList();
      if (words.isEmpty) continue;

      // 1) Coincidencia literal: admite que el nombre esté seguido de dosis.
      for (var start = 0; start < words.length; start++) {
        for (var n = 1; n <= 8 && start + n <= words.length; n++) {
          final phrase = words.sublist(start, start + n).join(' ');
          if (phrase.length < 5) continue;
          final alias = _exact[phrase];
          if (alias == null) continue;
          record(alias, phrase, item.value, item.photo, item.index,
              approximate: false, labeled: labeled);
        }
      }
      // 2) Casos como 'AM0XICILINA', 'PARACETANOL' o 'DOLO TAMOL'.
      // Evita comparar con todo el catálogo: índices por prefijo.
      for (var start = 0; start < words.length; start++) {
        final first = _fixOcrLetters(words[start]);
        if (first.length < 4) continue;
        final candidates = _firstPrefix[first.substring(0, 3)];
        if (candidates == null) continue;
        for (final entry in candidates) {
          final end = start + entry.tokenCount;
          // Tolerar palabra pegada/separada en un OCR: +-1 token.
          for (var delta = -1; delta <= 1; delta++) {
            final stop = end + delta;
            if (stop <= start || stop > words.length || stop - start > 8) continue;
            final observed = words.sublist(start, stop)
                .map(_fixOcrLetters).join(' ');
            if ((observed.length - entry.normalized.length).abs() > 2) continue;
            final allowance = entry.normalized.length >= 11 ? 2 : 1;
            final distance = _editDistanceBounded(
                observed.replaceAll(' ', ''),
                entry.normalized.replaceAll(' ', ''), allowance);
            if (distance <= allowance &&
                (distance > 0 ||
                 words.sublist(start, stop).join(' ') != entry.normalized)) {
              record(entry, observed, item.value, item.photo, item.index,
                  approximate: true, labeled: labeled);
            }
          }
        }
      }
    }
    final results = best.values.toList()
      ..sort((a, b) {
        final comparison = b.score.compareTo(a.score);
        return comparison != 0 ? comparison :
            b.observedName.length.compareTo(a.observedName.length);
      });
    return results.take(limit).toList();
  }

  static String _fixOcrLetters(String input) =>
      input.replaceAllMapped(RegExp(r'(?<=[a-z])0(?=[a-z])'), (_) => 'o')
          .replaceAllMapped(RegExp(r'(?<=[a-z])1(?=[a-z])'), (_) => 'i');

  static int _editDistanceBounded(String a, String b, int max) {
    if ((a.length - b.length).abs() > max) return max + 1;
    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final current = List<int>.filled(b.length + 1, 0);
      current[0] = i;
      var minimum = current[0];
      for (var j = 1; j <= b.length; j++) {
        current[j] = _min3(previous[j] + 1, current[j - 1] + 1,
            previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
        if (current[j] < minimum) minimum = current[j];
      }
      if (minimum > max) return max + 1;
      previous = current;
    }
    return previous[b.length];
  }

  static int _min3(int a, int b, int c) {
    final x = a < b ? a : b;
    return x < c ? x : c;
  }

  /// Compatibilidad con el uso anterior; ahora usa evidencia y orden de fotos.
  CatalogMatch? bestFromOcr(String text) {
    final options = namesFromOcr(text, limit: 1);
    return options.isEmpty ? null : options.first.catalog;
  }

  List<CatalogMatch> search(String input, {int limit = 8}) {
    final needle = norm(input);
    if (needle.length < 3 || !loaded) return [];
    final queryTokens = needle.split(' ').where((x) => x.length > 2).toSet();
    final matches = <CatalogMatch>[];
    for (final r in _rows) {
      if (r.length < 5) continue;
      final candidate = norm('${r[4]}');
      double score;
      if (candidate == needle) {
        score = 1.0;
      } else if (candidate.startsWith('$needle ')) {
        score = .90;
      } else if (needle.startsWith('$candidate ') && candidate.length >= 5) {
        score = .84;
      } else if (candidate.contains(needle) && needle.length >= 5) {
        score = .72;
      } else {
        if (queryTokens.isEmpty) continue;
        final tokens = candidate.split(' ').toSet();
        final overlap = queryTokens.intersection(tokens).length;
        score = overlap / queryTokens.length * .68;
        if (score < .55) continue;
      }
      matches.add(CatalogMatch('${r[0]}', '${r[1]}', '${r[2]}', '${r[3]}', score));
    }
    matches.sort((a, b) {
      final rank = b.score.compareTo(a.score);
      return rank != 0 ? rank : a.name.length.compareTo(b.name.length);
    });
    final unique = <String>{};
    return matches.where((e) => unique.add('${norm(e.name)}|${norm(e.strength)}'))
        .take(limit).toList();
  }
}
