import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'catalog_service.dart';

// Separate from the AI catalog. Only loaded when the user needs suggestions.
// Pre-sorted at packaging time; decoding takes place on a worker isolate.
List<List<String>> _decodeManualIndex(Uint8List bytes) =>
    (jsonDecode(utf8.decode(gzip.decode(bytes))) as List)
        .map((r) => (r as List).cast<String>()).toList(growable: false);

class ManualCatalog {
  List<List<String>>? _rows;
  Future<void>? _loading;
  bool get ready => _rows != null;
  Future<void> load() {
    if (ready) return Future<void>.value();
    return _loading ??= _load().whenComplete(() => _loading = null);
  }
  Future<void> _load() async {
    final data = await rootBundle.load('assets/catalog/manual_index.json.gz');
    _rows = await compute(_decodeManualIndex,
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  }
  ManualCatalog();
  @visibleForTesting
  ManualCatalog.forTesting(List<List<String>> rows) : _rows = rows;

  List<CatalogMatch> suggest(String query, {int limit = 6}) {
    final rows = _rows;
    final needle = CatalogService.norm(query);
    if (rows == null || needle.length < 3 || limit < 1) return [];
    // Binary search for the first prefix match; no full-catalog scan per key.
    var lo = 0, hi = rows.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (rows[mid][0].compareTo(needle) < 0) { lo = mid + 1; }
      else { hi = mid; }
    }
    final matches = <CatalogMatch>[];
    final seen = <String>{};
    for (var i = lo; i < rows.length && rows[i][0].startsWith(needle); i++) {
      final row = rows[i];
      final identity = '${row[1]}\u001f${row[2]}\u001f${row[3]}';
      if (!seen.add(identity)) continue;
      final local = row[4] == 'ARCSA_ECUADOR';
      final rank = (local ? 2.0 : 0.0) + (row[0] == needle ? 1.0 : .5);
      final item = CatalogMatch(row[1], row[2], row[3], row[4], rank);
      matches.add(item);
    }
    matches.sort((a,b) {
      final score = b.score.compareTo(a.score);
      if (score != 0) return score;
      final length = a.name.length.compareTo(b.name.length);
      return length != 0 ? length : a.name.compareTo(b.name);
    });
    return matches.take(limit).toList(growable: false);
  }
}
