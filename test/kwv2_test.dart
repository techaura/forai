import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/crypto/kwv2_crypto.dart';
import 'package:keywallet_multios/core/formats/kwv2.dart';

// Node.js 24 crypto.argon2Sync('argon2id') + aes-256-gcm. The 68-byte
// header is AAD. Fixed salt and nonce are only for this reference vector.
const _fixture =
    'S1dWMgETBAAAAAEAAwAAACoAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAxMjM0NTY3ODlhYmNkZWYAAAAAAAAAAAAAAADC2xiF/lok6cM7QekUtGCRrtjzW6OdWLqjBiUbAZtGjBthToWee5ssqRu9Mq7wV85JGrCAmP0x4ZIFEQBjkPvknpoedA==';

void main() {
  test(
    'password policy counts Unicode characters and ignores edge padding',
    () {
      expect(MasterPassword.accepts('   abcdefghijklmn   '), isFalse);
      expect(MasterPassword.accepts('abcdefghijklmn🦊'), isTrue);
      expect(MasterPassword.accepts('🦊' * 15), isFalse);
      expect(MasterPassword.accepts('123456789012345'), isFalse);
      expect(MasterPassword.accepts('passwordPASSWORD'), isFalse);
      expect(MasterPassword.accepts(' ' * 20), isFalse);
    },
  );

  test('rejects unknown profiles, flags and truncated files before KDF', () {
    final raw = base64Decode(_fixture);
    for (final offset in [0, 4, 5, 6, 7, 8, 11, 12, 15]) {
      final changed = Uint8List.fromList(raw);
      changed[offset] ^= 0xff;
      expect(() => Kwv2Container.parse(changed), throwsFormatException);
    }
    expect(
      () => Kwv2Container.parse(raw.sublist(0, 83)),
      throwsFormatException,
    );
  });

  test(
    'opens independent Argon2id vector and authenticates metadata and payload',
    () async {
      final raw = base64Decode(_fixture);
      final box = Kwv2Container.parse(raw);
      final key = await Kwv2Key.unlock(box, 'KeyWallet test 🦊');
      addTearDown(key.destroy);
      expect(box.revision, 42);
      expect((await key.decrypt(box)).root.name, 'hello');
      for (final offset in [16, 24, 40, 56, 68, raw.length - 1]) {
        final changed = Uint8List.fromList(raw);
        changed[offset] ^= 1;
        await expectLater(
          key.decrypt(Kwv2Container.parse(changed)),
          throwsA(isA<SecretBoxAuthenticationError>()),
        );
      }
    },
  );
}
