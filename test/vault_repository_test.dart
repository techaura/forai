import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/crypto/kwv1_crypto.dart';
import 'package:keywallet_multios/core/formats/kwv2.dart';
import 'package:keywallet_multios/core/vault/vault_repository.dart';

import 'test_revision_store.dart';

// Written by 536a662 with a one-character password and one PBKDF2 iteration.
const _legacyVault =
    'S1dWMQEAAAADAAAAAAAAAOSlFEOdVga3kCzHV+ijztA/6OJ9Nx9i1EireMU5fheY'
    'eXJBgL5iVs6wjHXlsQeP3B44GOSoSVZtNrJMGg4S3gt+TOhHQQ3tJnEffoHx9okd'
    'gwamJP7fvfQeLWhmsqtku8RurunY1Ph8Q2iagCmwNP12162zZy/E9C4K9rhZlNl5'
    '59eKFTbj2KBErxv+H2NDkMVUlT9Hdc/RDFLn/fcmAlPE9O0YFztxnjR7naBs2A1h'
    'UYpnIVY7XEX33YBPB9E2V4dhn+BzIHt4jg==';

void main() {
  const password = 'blue paper winter trumpet';
  const replacement = 'липа весна дерево часы';
  late VaultRepository repo;
  late File target;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('kwv2-');
    addTearDown(() => dir.delete(recursive: true));
    repo = VaultRepository(directory: dir, store: TestRevisionStore());
    target = File('${dir.path}/${VaultRepository.localFileName}');
  });

  Future<String?> unexpectedPrompt() async => fail('Unexpected migration');

  test('weak password and invalid import cannot create a vault', () async {
    await expectLater(repo.create('x'), throwsArgumentError);
    final raw = base64Decode(_legacyVault);
    raw.last ^= 1;
    await expectLater(
      repo.open(
        password: 'x',
        imported: raw,
        confirm: unexpectedReview,
        requestMigration: unexpectedPrompt,
      ),
      throwsA(isA<Kwv1CryptoException>()),
    );
    expect(await repo.exists(), isFalse);
  });

  test(
    'checks old credentials before migration, cancellation and write failure preserve KWV1',
    () async {
      final raw = base64Decode(_legacyVault);
      await target.writeAsBytes(raw);
      await expectLater(
        repo.open(
          password: 'bad',
          requestMigration: unexpectedPrompt,
          confirm: unexpectedReview,
        ),
        throwsA(isA<Kwv1CryptoException>()),
      );
      expect(
        await repo.open(
          password: 'x',
          requestMigration: () async => null,
          confirm: unexpectedReview,
        ),
        isNull,
      );
      await expectLater(
        repo.open(
          password: 'x',
          requestMigration: () async => 'short',
          confirm: unexpectedReview,
        ),
        throwsArgumentError,
      );
      expect(await repo.readRaw(), raw);
      final blocker = await Directory('${target.path}.tmp').create();
      await expectLater(
        repo.open(
          password: 'x',
          requestMigration: () async => password,
          confirm: unexpectedReview,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await repo.readRaw(), raw);
      await blocker.delete();
      final opened =
          (await repo.open(
            password: 'x',
            confirm: unexpectedReview,
            requestMigration: () async => password,
          ))!;
      addTearDown(opened.key.destroy);
      expect(Kwv2Container.parse(await repo.readRaw()).revision, 3);
      expect(await File('${target.path}.bak').exists(), isFalse);
    },
  );

  test('recovers interrupted replacement before probing for a vault', () async {
    final raw = base64Decode(_legacyVault);
    await File('${target.path}.bak').writeAsBytes(raw);
    expect(await repo.exists(), isTrue);
    expect(await repo.readRaw(), raw);
  });

  test(
    'save rotates nonce, rekey preserves ID and rejects previous password',
    () async {
      final created = await repo.create(password);
      final first = Kwv2Container.parse(await repo.readRaw());
      created.vault.root.name = 'Secret note';
      final saved = await repo.save(created);
      final raw = await repo.readRaw();
      final second = Kwv2Container.parse(raw);
      expect(second.nonce, isNot(first.nonce));
      expect(second.vaultId, first.vaultId);
      expect(second.revision, 2);
      await expectLater(
        repo.changePassword(saved, 'wrong', replacement),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      await expectLater(
        repo.changePassword(saved, password, 'x'),
        throwsArgumentError,
      );
      expect(await repo.readRaw(), raw);
      final changed = await repo.changePassword(saved, password, replacement);
      saved.key.destroy();
      changed.key.destroy();
      final current = await repo.readRaw();
      final third = Kwv2Container.parse(current);
      expect(third.vaultId, first.vaultId);
      expect(third.salt, isNot(second.salt));
      expect(third.revision, 3);
      await expectLater(
        repo.open(
          password: password,
          requestMigration: unexpectedPrompt,
          confirm: unexpectedReview,
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      raw.last ^= 1;
      await expectLater(
        repo.open(
          password: password,
          imported: raw,
          confirm: unexpectedReview,
          requestMigration: unexpectedPrompt,
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      expect(await repo.readRaw(), current);
      final reopened =
          (await repo.open(
            password: replacement,
            confirm: unexpectedReview,
            requestMigration: unexpectedPrompt,
          ))!;
      addTearDown(reopened.key.destroy);
      expect(reopened.vault.root.name, 'Secret note');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
