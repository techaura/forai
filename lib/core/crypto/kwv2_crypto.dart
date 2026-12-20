import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import '../formats/kwv2.dart';
import '../vault/vault.dart';

class MasterPassword {
  static const minLength = 15;

  static bool accepts(String password) {
    final phrase = password.trim();
    if (phrase.runes.length < minLength) return false;
    // Reject short repeating patterns, including repeated digits and words.
    final lower = phrase.toLowerCase();
    if ('12345678901234567890'.contains(lower)) return false;
    for (var period = 1; period <= 10 && period * 2 <= lower.length; period++) {
      if (lower.startsWith(lower.substring(period))) return false;
    }
    return true;
  }
}

/// One derived key per unlocked session. A fresh nonce is mandatory on every
/// write. A new password or migration always creates a fresh salt and key.
class Kwv2Key {
  static final _random = Random.secure();
  static final _aes = AesGcm.with256bits();
  final SecretKeyData _key;
  final Uint8List _salt;
  final Uint8List _vaultId;

  Kwv2Key._(this._key, this._salt, this._vaultId);

  void destroy() => _key.destroy();

  static Uint8List _randomBytes(int count) =>
      Uint8List.fromList(List.generate(count, (_) => _random.nextInt(256)));

  static Future<SecretKeyData> _derive(String password, Uint8List salt) {
    // Keep the memory-hard operation off the UI isolate. Four Argon2 lanes
    // are part of the file format even when evaluated by a single worker.
    return Isolate.run(() async {
      const algorithm = DartArgon2id(
        memory: Kwv2Container.memoryKiB,
        iterations: Kwv2Container.passes,
        parallelism: Kwv2Container.lanes,
        hashLength: 32,
        maxIsolates: 0,
      );
      final input = SecretKeyData(
        utf8.encode(password),
        overwriteWhenDestroyed: true,
      );
      try {
        final result = await algorithm.deriveKey(secretKey: input, nonce: salt);
        return SecretKeyData(
          await result.extractBytes(),
          overwriteWhenDestroyed: true,
        );
      } finally {
        input.destroy();
      }
    });
  }

  static Future<Kwv2Key> create(String password, {Kwv2Key? previous}) async {
    if (!MasterPassword.accepts(password)) {
      throw ArgumentError('Weak master password');
    }
    final salt = _randomBytes(16);
    final key = await _derive(password, salt);
    return Kwv2Key._(key, salt, previous?._vaultId ?? _randomBytes(16));
  }

  static Future<Kwv2Key> unlock(
    Kwv2Container container,
    String password,
  ) async {
    final salt = container.salt;
    final key = await _derive(password, salt);
    return Kwv2Key._(key, salt, container.vaultId);
  }

  Future<bool> matches(String password) async {
    final candidate = await _derive(password, _salt);
    try {
      return candidate == _key;
    } finally {
      candidate.destroy();
    }
  }

  Future<Uint8List> encrypt(
    Vault vault,
    int revision, {
    ContainerPurpose purpose = ContainerPurpose.vault,
  }) async {
    vault.validate();
    final nonce = _randomBytes(12);
    final header = Kwv2Container.buildHeader(
      purpose: purpose,
      revision: revision,
      vaultId: _vaultId,
      salt: _salt,
      nonce: nonce,
    );
    final plain =
        purpose == ContainerPurpose.module
            ? _padModule(vault.toUtf8Bytes())
            : vault.toUtf8Bytes();
    try {
      final box = await _aes.encrypt(
        plain,
        secretKey: _key,
        nonce: nonce,
        aad: header,
      );
      return (BytesBuilder(copy: false)
            ..add(header)
            ..add(box.cipherText)
            ..add(box.mac.bytes))
          .takeBytes();
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  // Both the true length and the random padding are inside the AEAD envelope.
  static Uint8List _padModule(Uint8List payload) {
    try {
      if (payload.length > 0xffffffff) throw ArgumentError('Module too large');
      final padded = Uint8List(
        Kwv2Container.moduleSize(payload.length) -
            Kwv2Container.headerLength -
            Kwv2Container.tagLength,
      );
      ByteData.sublistView(padded).setUint32(0, payload.length, Endian.little);
      const start = Kwv2Container.moduleLengthSize;
      final end = start + payload.length;
      padded.setRange(start, end, payload);
      padded.setRange(end, padded.length, _randomBytes(padded.length - end));
      return padded;
    } finally {
      payload.fillRange(0, payload.length, 0);
    }
  }

  Future<Vault> decrypt(Kwv2Container container) async {
    final box = SecretBox(
      container.cipherText,
      nonce: container.nonce,
      mac: Mac(container.tag),
    );
    final decrypted = await _aes.decrypt(
      box,
      secretKey: _key,
      aad: container.header,
    );
    final plain =
        decrypted is Uint8List ? decrypted : Uint8List.fromList(decrypted);
    if (!identical(plain, decrypted)) {
      decrypted.fillRange(0, decrypted.length, 0);
    }
    try {
      if (container.purpose == ContainerPurpose.module) {
        const start = Kwv2Container.moduleLengthSize;
        final length = ByteData.sublistView(plain).getUint32(0, Endian.little);
        final padding = plain.length - start - length;
        if (length == 0 ||
            padding < 0 ||
            padding >= Kwv2Container.moduleBlockSize) {
          throw const FormatException('Invalid module length');
        }
        return Vault.fromUtf8Bytes(
          Uint8List.sublistView(plain, start, start + length),
        );
      }
      return Vault.fromUtf8Bytes(plain);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }
}
