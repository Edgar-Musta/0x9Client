import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Password and PIN hashing for on-device authentication.
///
/// Credentials never leave the device in plain form: the same PBKDF2-HMAC-SHA256
/// scheme protects both fields, with a per-credential random salt. The stored
/// format is `pbkdf2_sha256$iterations$salt$derived`.
class LocalCredentials {
  const LocalCredentials._();

  static const int _iterations = 120000;
  static const int _saltBytes = 16;
  static const int _keyBits = 256;
  static const String _prefix = 'pbkdf2_sha256';

  static final RegExp pinPattern = RegExp(r'^[0-9]{4,6}$');
  static final RegExp emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final RegExp phonePattern = RegExp(r'^\+?[0-9][0-9 \-]{7,16}$');

  static Future<String> hashSecret(String secret) async {
    final random = Random.secure();
    final salt = List<int>.generate(_saltBytes, (_) => random.nextInt(256));
    final derived = await _derive(secret, salt, _iterations);
    return '$_prefix\$$_iterations\$${base64Encode(salt)}\$${base64Encode(derived)}';
  }

  static Future<bool> verifySecret(String secret, String encoded) async {
    final parts = encoded.split(r'$');
    if (parts.length != 4 || parts.first != _prefix) return false;
    final iterations = int.tryParse(parts[1]);
    if (iterations == null || iterations < 1000) return false;
    final List<int> salt;
    final List<int> expected;
    try {
      salt = base64Decode(parts[2]);
      expected = base64Decode(parts[3]);
    } on FormatException {
      return false;
    }
    final derived = await _derive(secret, salt, iterations);
    if (derived.length != expected.length) return false;
    var difference = 0;
    for (var i = 0; i < derived.length; i++) {
      difference |= derived[i] ^ expected[i];
    }
    return difference == 0;
  }

  static Future<List<int>> _derive(
    String secret,
    List<int> salt,
    int iterations,
  ) async {
    final algorithm = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: _keyBits,
    );
    final key = await algorithm.deriveKey(
      secretKey: SecretKey(utf8.encode(secret)),
      nonce: salt,
    );
    return key.extractBytes();
  }
}
