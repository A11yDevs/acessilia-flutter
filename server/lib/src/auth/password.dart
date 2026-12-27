import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:hashlib/hashlib.dart';

/// Argon2id password hasher compatible with the `acessilia-ufg` policy
/// (memoryCost = 64 MiB, timeCost = 3, parallelism = 1).
///
/// Hashes are stored as PHC strings (`$argon2id$v=19$m=...,t=...,p=...$salt$hash`),
/// the same shape produced by the Node `argon2` package used by the original
/// project, so databases can move between the two implementations.
class PasswordHasher {
  const PasswordHasher({
    this.memoryKb = 65536,
    this.iterations = 3,
    this.parallelism = 1,
    this.saltBytes = 16,
    this.hashBytes = 32,
  });

  final int memoryKb;
  final int iterations;
  final int parallelism;
  final int saltBytes;
  final int hashBytes;

  static const PasswordHasher defaultHasher = PasswordHasher();

  Argon2Security get _security => Argon2Security(
    'acessilia-ufg',
    m: memoryKb,
    p: parallelism,
    t: iterations,
  );

  /// Hashes [password] with a fresh random salt and returns a PHC string.
  String hash(String password) {
    final salt = _randomBytes(saltBytes);
    final digest = argon2id(
      utf8.encode(password),
      salt,
      hashLength: hashBytes,
      security: _security,
    );
    return _encodePhc(
      memoryKb: memoryKb,
      iterations: iterations,
      parallelism: parallelism,
      salt: salt,
      hash: digest.bytes,
    );
  }

  /// Verifies [password] against a PHC-encoded [encoded] hash using a
  /// constant-time comparison.
  ///
  /// Returns `false` for malformed hashes instead of throwing, so callers can
  /// treat corrupt records as failed authentication.
  bool verify(String password, String encoded) {
    try {
      final parsed = _ParsedPhc.parse(encoded);
      if (parsed == null) {
        return false;
      }
      final digest = argon2id(
        utf8.encode(password),
        parsed.salt,
        hashLength: parsed.hash.length,
        security: Argon2Security(
          'stored',
          m: parsed.memoryKb,
          p: parsed.parallelism,
          t: parsed.iterations,
        ),
      );
      return _constantTimeEquals(digest.bytes, parsed.hash);
    } catch (_) {
      return false;
    }
  }

  /// Whether [encoded] uses weaker parameters than the current policy and
  /// should be re-hashed after a successful login.
  bool needsRehash(String encoded) {
    final parsed = _ParsedPhc.parse(encoded);
    if (parsed == null) {
      return true;
    }
    return parsed.memoryKb < memoryKb ||
        parsed.iterations < iterations ||
        parsed.parallelism != parallelism ||
        parsed.hash.length < hashBytes;
  }

  List<int> _randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256)),
    );
  }

  String _encodePhc({
    required int memoryKb,
    required int iterations,
    required int parallelism,
    required List<int> salt,
    required List<int> hash,
  }) {
    return '\$argon2id\$v=19\$m=$memoryKb,t=$iterations,p=$parallelism'
        '\$${_b64Encode(salt)}\$${_b64Encode(hash)}';
  }

  /// Base64 without padding, as required by the PHC string format.
  static String _b64Encode(List<int> bytes) =>
      base64.encode(bytes).replaceAll('=', '');

  static Uint8List _b64Decode(String value) {
    final padding = (4 - value.length % 4) % 4;
    return base64.decode(value + ('=' * padding));
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

class _ParsedPhc {
  _ParsedPhc({
    required this.memoryKb,
    required this.iterations,
    required this.parallelism,
    required this.salt,
    required this.hash,
  });

  final int memoryKb;
  final int iterations;
  final int parallelism;
  final List<int> salt;
  final List<int> hash;

  static _ParsedPhc? parse(String encoded) {
    final parts = encoded.split('\$');
    // ['', 'argon2id', 'v=19', 'm=...,t=...,p=...', salt, hash]
    if (parts.length != 6 || parts[1] != 'argon2id') {
      return null;
    }
    final params = <String, int>{};
    for (final pair in parts[3].split(',')) {
      final kv = pair.split('=');
      if (kv.length != 2) {
        return null;
      }
      final value = int.tryParse(kv[1]);
      if (value == null) {
        return null;
      }
      params[kv[0]] = value;
    }
    final memoryKb = params['m'] ?? 65536;
    final iterations = params['t'] ?? 3;
    final parallelism = params['p'] ?? 1;
    // Teto nos parâmetros gravados: um hash adulterado com m/t/p
    // gigantes não pode transformar o login em DoS de memória/CPU.
    // Os limites ficam bem acima da política atual (64 MiB, t=3).
    if (memoryKb <= 0 ||
        memoryKb > 262144 ||
        iterations <= 0 ||
        iterations > 10 ||
        parallelism <= 0 ||
        parallelism > 8) {
      return null;
    }
    try {
      final salt = PasswordHasher._b64Decode(parts[4]);
      final hash = PasswordHasher._b64Decode(parts[5]);
      if (salt.length < 8 ||
          salt.length > 64 ||
          hash.length < 16 ||
          hash.length > 64) {
        return null;
      }
      return _ParsedPhc(
        memoryKb: memoryKb,
        iterations: iterations,
        parallelism: parallelism,
        salt: salt,
        hash: hash,
      );
    } catch (_) {
      return null;
    }
  }
}
