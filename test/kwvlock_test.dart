import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/crypto/kwvlock.dart';
import 'package:keywallet_multios/core/vault/vault.dart';
import 'package:keywallet_multios/services/lock_file_service.dart';

// Archive created with the pre-SEC-2 writer (536a662) and a synthetic key.
const _archive =
    'S1ZMMQEAVADu3Yg9oKlFFZPcCjjlg/t3bquKcu8un0Gp9m6037rC/znl03ZrIBaS'
    'MM+IBIBWjy9A0UlCdW6AzxZm0NbOJtdeaaAdj10ScY6fdMsqDAYvP+R7gxn9tuDI'
    'HkgSfkK5hEDleURRYG4XLYPR9cjwCmT732arMMy2jKKc/1aHbV5eYYbsNojYbz0T'
    'RX6U4tx4CtZQvHT9FdpVZlL7tUzZYfZFdum/HEGNe1UO+YObYHcllLtF41W537Iu'
    's4eQVzP9yXuFgQI8LeC71zGCWEB/NDcLj4w5VWM7JgtFeEmc';

void main() {
  final seed = Uint8List.fromList(List.generate(32, (i) => i));

  test('opens a pre-SEC-2 ZIP archive', () async {
    final clear = await KwvLockCrypto.decrypt(
      locked: base64Decode(_archive),
      recipientPrivateKey: seed,
    );
    final file = ZipDecoder().decodeBytes(clear, verify: true).single;
    expect(file.name, 'note.txt');
    expect(utf8.decode(file.readBytes()!), 'Before SEC-2');
  });

  // Both inputs produce an all-zero X25519 result. The second catches
  // implementations that only check whether the public key itself is zero.
  for (final firstByte in [0, 1]) {
    final invalid = Uint8List(32)..first = firstByte;

    test('rejects recipient key $firstByte before encryption', () async {
      await expectLater(
        KwvLockCrypto.encrypt(payload: const [1, 2], recipientPublicKey: invalid),
        throwsA(isA<InvalidX25519KeyException>()),
      );
    });

    test('rejects ephemeral key $firstByte before creating output', () async {
      final directory = await Directory.systemTemp.createTemp('kwvlock-test-');
      addTearDown(() => directory.delete(recursive: true));
      final archive = base64Decode(_archive)..setRange(24, 56, invalid);
      await expectLater(
        LockFileService.unlockToSiblingDirectory(
          picked: PickedLockedFile(
            name: 'sample.kwvlock',
            uri: directory.uri.resolve('sample.kwvlock'),
            bytes: archive,
          ),
          recipient: LockKeyRef(
            node: Vault.empty().root,
            publicKey: null,
            privateKey: seed,
          ),
          destinationDialogTitle: '',
        ),
        throwsA(isA<InvalidX25519KeyException>()),
      );
      expect(await directory.list().isEmpty, isTrue);
    });
  }

  test('KWVLOCK X25519/AES-GCM round trip and recipient fingerprint', () async {
    final x25519 = X25519();
    final pair = await x25519.newKeyPair();
    final privateKey = Uint8List.fromList(await pair.extractPrivateKeyBytes());
    final publicKey = await pair.extractPublicKey();
    final payload = Uint8List.fromList(List<int>.generate(4096, (i) => i & 0xff));

    final locked = await KwvLockCrypto.encrypt(
      payload: payload,
      recipientPublicKey: publicKey.bytes,
    );

    expect(KwvLockCrypto.methodFromContainer(locked), KwvLockCrypto.methodX25519AesGcm);
    final expectedId = await KwvLockCrypto.recipientId(publicKey.bytes);
    expect(KwvLockCrypto.recipientIdFromContainer(locked), orderedEquals(expectedId));

    final clear = await KwvLockCrypto.decrypt(
      locked: locked,
      recipientPrivateKey: privateKey,
    );
    expect(clear, orderedEquals(payload));
  });

  test('KWVLOCK rejects a different recipient private key', () async {
    final x25519 = X25519();
    final recipient = await x25519.newKeyPair();
    final recipientPublic = await recipient.extractPublicKey();
    final wrong = await x25519.newKeyPair();
    final wrongPrivate = await wrong.extractPrivateKeyBytes();

    final locked = await KwvLockCrypto.encrypt(
      payload: const [1, 2, 3, 4],
      recipientPublicKey: recipientPublic.bytes,
    );

    await expectLater(
      KwvLockCrypto.decrypt(
        locked: locked,
        recipientPrivateKey: wrongPrivate,
      ),
      throwsA(isA<StateError>()),
    );
  });
}
