import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Optional local access gate, not cloud authentication or database encryption.
class LocalAccess extends ChangeNotifier {
  static const _key = 'medikit_local_account_v1';
  Map<String, dynamic>? _account;
  bool isReady = false;
  bool open = false;
  bool get hasAccount => _account != null;
  String get name => '${_account?['name'] ?? ''}';
  String? error;
  int _failed = 0;
  DateTime? _retryAt;
  bool get throttled => _retryAt?.isAfter(DateTime.now()) ?? false;

  Future<void> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) {
        final account = jsonDecode(raw);
        if (account is! Map<String,dynamic> || account['salt'] is! String ||
            account['hash'] is! String || account['recovery'] is! String) {
          throw const FormatException('Invalid local account');
        }
        _account = account;
      }
    } catch (e) { error = '$e'; }
    finally { isReady = true; notifyListeners(); }
  }
  static String _random([int size = 18]) {
    final rng = Random.secure();
    return base64Url.encode(List<int>.generate(size, (_) => rng.nextInt(256))).replaceAll('=', '');
  }
  // PBKDF2-HMAC-SHA256, one 256-bit block, on a worker isolate.
  static String _derive(List<String> args) {
    final password = utf8.encode(args[0]);
    final salt = utf8.encode(args[1]);
    final hmac = Hmac(sha256, password);
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final output = List<int>.of(u);
    for (var i = 1; i < 120000; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < output.length; j++) { output[j] ^= u[j]; }
    }
    return base64Url.encode(output);
  }
  static String _recoveryDigest(String recovery, String salt) => sha256.convert(utf8.encode('$salt:${recovery.trim()}')).toString();
  static bool _equal(String a, String b) {
    var diff = a.length ^ b.length;
    for (var i = 0; i < min(a.length,b.length); i++) { diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i); }
    return diff == 0;
  }
  Future<void> _persist(Map<String,dynamic> account) async {
    if (!await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(account))) {
      throw StateError('Could not save local account');
    }
    _account = account;
  }
  Future<String> create(String name, String password) async {
    if (hasAccount || error != null || name.trim().isEmpty || password.length < 8 || password.length > 128) throw ArgumentError('Invalid local account');
    final salt = _random(), recovery = _random();
    final hash = await compute(_derive, [password, salt]);
    await _persist({'name': name.trim(), 'salt': salt, 'hash': hash, 'recovery': _recoveryDigest(recovery,salt)});
    return recovery;
  }
  Future<bool> login(String password) async {
    if (_account == null || throttled || password.length > 128) return false;
    final hash = await compute(_derive, [password, '${_account!['salt']}']);
    final ok = _equal(hash, '${_account!['hash']}');
    if (ok) { _failed = 0; _retryAt = null; open = true; notifyListeners(); }
    else { _failed++; if (_failed >= 5) { _retryAt = DateTime.now().add(const Duration(seconds:30)); _failed = 0; } }
    return ok;
  }
  Future<String?> reset(String code, String password) async {
    if (_account == null || throttled || password.length < 8 || password.length > 128 || code.length > 128) return null;
    final oldSalt = '${_account!['salt']}';
    if (!_equal(_recoveryDigest(code, oldSalt), '${_account!['recovery']}')) {
      _failed++; if (_failed >= 5) { _retryAt = DateTime.now().add(const Duration(seconds:30)); _failed = 0; }
      return null;
    }
    final salt = _random(), recovery = _random();
    await _persist({'name': name, 'salt': salt, 'hash': await compute(_derive,[password,salt]), 'recovery': _recoveryDigest(recovery,salt)});
    _failed = 0; _retryAt = null;
    return recovery;
  }
  void enter() { if (error == null) { open = true; notifyListeners(); } }
  void lock() { open = false; notifyListeners(); }
}
