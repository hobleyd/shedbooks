// Copyright (C) 2026 David Hobley
//
// This file is part of Shedbooks.
//
// Shedbooks is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Shedbooks is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with Shedbooks. If not, see <https://www.gnu.org/licenses/>.

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Provides gzip compression and AES-256-GCM encryption for backup files.
///
/// File format: [magic(4)] [nonce(12)] [AES-GCM(gzip(plaintext)) + tag(16)]
///
/// The [SBK1] magic header lets [isEncrypted] distinguish new encrypted
/// backups from legacy plain-JSON files so restore can handle both.
///
/// The secret comes from the `BACKUP_KEY` environment variable (required at
/// startup — see bin/server.dart); it is hashed with SHA-256 to produce the
/// 32-byte AES key. New backups are always encrypted with it.
///
/// [previousSecrets] are tried, in order, when decrypting a backup the
/// current key can't open — so rotating `BACKUP_KEY` never strands older
/// backups. They are never used to encrypt.
class BackupCrypto {
  static const List<int> _magic = [0x53, 0x42, 0x4B, 0x31]; // 'SBK1'
  static const int _nonceLength = 12;

  /// The key every backup was encrypted with before `BACKUP_KEY` was
  /// deployed. It is public (it's in this source file), so it is accepted
  /// for restoring those old backups only, and must never be the current key.
  static const String legacyDefaultSecret = 'shedbooks-backup-default-key-v1';

  final Uint8List _key;
  final List<Uint8List> _previousKeys;

  BackupCrypto(String secret, {List<String> previousSecrets = const []})
      : _key = _deriveKey(secret),
        _previousKeys = previousSecrets.map(_deriveKey).toList();

  /// Returns true if [bytes] begins with the SBK1 magic header.
  static bool isEncrypted(List<int> bytes) =>
      bytes.length >= 4 &&
      bytes[0] == _magic[0] &&
      bytes[1] == _magic[1] &&
      bytes[2] == _magic[2] &&
      bytes[3] == _magic[3];

  /// Gzip-compresses then AES-256-GCM-encrypts [plaintext].
  ///
  /// Returns [magic(4) | nonce(12) | ciphertext+tag(n+16)].
  Uint8List encryptAndCompress(List<int> plaintext) {
    final compressed = GZipCodec().encode(plaintext);
    final nonce = _randomBytes(_nonceLength);
    final cipher = _buildCipher(forEncryption: true, nonce: nonce);

    final input = Uint8List.fromList(compressed);
    final output = Uint8List(cipher.getOutputSize(input.length));
    var offset = cipher.processBytes(input, 0, input.length, output, 0);
    offset += cipher.doFinal(output, offset);

    return Uint8List.fromList([..._magic, ...nonce, ...output.sublist(0, offset)]);
  }

  /// AES-256-GCM-decrypts then gzip-decompresses [data], trying the current
  /// key first and then each previous key.
  ///
  /// Throws [FormatException] when [data] lacks the SBK1 magic header.
  /// Throws [ArgumentError] when no key's GCM tag matches (wrong key or
  /// tampered data).
  Uint8List decryptAndDecompress(Uint8List data) {
    if (!isEncrypted(data)) {
      throw FormatException('Not a SBK1 encrypted backup');
    }
    ArgumentError? lastError;
    for (final Uint8List key in [_key, ..._previousKeys]) {
      try {
        return _decryptWith(key, data);
      } on ArgumentError catch (e) {
        lastError = e;
      }
    }
    throw lastError!;
  }

  Uint8List _decryptWith(Uint8List key, Uint8List data) {
    final nonce = data.sublist(4, 4 + _nonceLength);
    final cipherAndTag = data.sublist(4 + _nonceLength);

    final cipher = _buildCipher(forEncryption: false, nonce: nonce, key: key);
    final input = Uint8List.fromList(cipherAndTag);
    final output = Uint8List(cipher.getOutputSize(input.length));
    try {
      var offset = cipher.processBytes(input, 0, input.length, output, 0);
      offset += cipher.doFinal(output, offset);
      final decompressed = GZipCodec().decode(output.sublist(0, offset));
      return Uint8List.fromList(decompressed);
    } on InvalidCipherTextException catch (e) {
      throw ArgumentError('Decryption failed — wrong key or corrupted data: $e');
    }
  }

  GCMBlockCipher _buildCipher({
    required bool forEncryption,
    required Uint8List nonce,
    Uint8List? key,
  }) {
    final cipher = GCMBlockCipher(AESEngine());
    cipher.init(
      forEncryption,
      AEADParameters(KeyParameter(key ?? _key), 128, nonce, Uint8List(0)),
    );
    return cipher;
  }

  static Uint8List _deriveKey(String secret) =>
      SHA256Digest().process(Uint8List.fromList(utf8.encode(secret)));

  static Uint8List _randomBytes(int length) {
    final rng = Random.secure();
    return Uint8List.fromList(List.generate(length, (_) => rng.nextInt(256)));
  }
}
