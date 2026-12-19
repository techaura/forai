import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/vault/revision_store.dart';
import 'package:keywallet_multios/core/vault/vault_files.dart';
import 'package:keywallet_multios/core/vault/vault_repository.dart';

import 'test_revision_store.dart';

void main() {
  const password = 'apricot sunset amber telescope';
  late Directory root;
  late Directory current;
  late File target;
  late TestRevisionStore store;
  late VaultRepository repo;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('walletwally-');
    addTearDown(() => root.delete(recursive: true));
    current = Directory('${root.path}/WalletWally');
    target = File('${current.path}/vault.kwvault');
    store = TestRevisionStore();
    repo = VaultRepository(directory: current, store: store);
  });

  Future<OpenedVault?> open({
    Uint8List? imported,
    ConfirmVault confirm = unexpectedReview,
  }) async {
    final opened = await repo.open(
      password: password,
      imported: imported,
      confirm: confirm,
      requestMigration: () async => fail('Unexpected KWV1 migration'),
    );
    if (opened != null) addTearDown(opened.key.destroy);
    return opened;
  }

  test(
    'local rollback 8 to 7 requires consent, restores as 9 and reopens',
    () async {
      var wallet = await repo.create(password);
      addTearDown(wallet.key.destroy);
      while (wallet.revision < 7) {
        wallet = await repo.save(wallet);
      }
      final seven = await target.readAsBytes();
      wallet.vault.root.name = 'newer';
      wallet = await repo.save(wallet);
      expect(wallet.revision, 8);
      await target.writeAsBytes(seven);
      await expectLater(
        repo.save(wallet),
        throwsA(isA<RevisionStoreException>()),
      );
      await expectLater(
        repo.readRaw(opened: wallet),
        throwsA(isA<RevisionStoreException>()),
      );
      expect(
        await open(
          confirm: (reason, incoming, previous) async {
            expect(reason, VaultReview.rollback);
            expect(incoming, 7);
            expect(previous, 8);
            return false;
          },
        ),
        isNull,
      );
      expect(store.active!.revision, 8);
      expect(await target.readAsBytes(), seven);
      final restored =
          (await open(
            confirm: (reason, _, _) async => reason == VaultReview.rollback,
          ))!;
      expect(restored.revision, 9);
      expect(restored.vault.root.name, 'WalletWally');
      expect(store.active!.id, wallet.stamp.id);
      expect((await open())!.revision, 9);
    },
  );

  test(
    'authenticates first, distinguishes conflicts, remembers switched wallets',
    () async {
      final first = await repo.create(password);
      addTearDown(first.key.destroy);
      final original = await repo.readRaw();
      final branch = await first.key.encrypt(first.vault, 1);
      final corrupted = Uint8List.fromList(branch)..last ^= 1;
      await expectLater(
        open(imported: corrupted),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      final merged =
          (await open(
            imported: branch,
            confirm: (reason, _, _) async => reason == VaultReview.conflict,
          ))!;
      expect(merged.revision, 2);

      final otherRepo = VaultRepository(
        directory: Directory('${root.path}/other'),
        store: TestRevisionStore(),
      );
      final other = await otherRepo.create(password);
      addTearDown(other.key.destroy);
      final replacement = await otherRepo.readRaw();
      expect(
        await open(
          imported: replacement,
          confirm: (reason, _, _) async {
            expect(reason, VaultReview.replacement);
            return false;
          },
        ),
        isNull,
      );
      expect(store.active, merged.stamp);
      expect(
        (await open(
          imported: replacement,
          confirm: (reason, _, _) async => reason == VaultReview.replacement,
        ))!.stamp,
        other.stamp,
      );
      expect(
        await open(
          imported: original,
          confirm: (reason, incoming, previous) async {
            expect(reason, VaultReview.rollback);
            expect(previous, 2);
            return false;
          },
        ),
        isNull,
      );
      expect(await target.readAsBytes(), replacement);
      expect((await open())!.stamp, other.stamp);
    },
  );

  test(
    'first Windows upgrade copies the accepted vault and preserves user settings',
    () async {
      final old = Directory('${root.path}/ProductName');
      final before = VaultRepository(
        directory: old,
        store: TestRevisionStore(),
      );
      final original = await before.create(password);
      addTearDown(original.key.destroy);
      final bytes = await before.readRaw();
      await File(
        '${old.path}/shared_preferences.json',
      ).writeAsString('{"language":"ua"}');
      await migrateWindowsPreferences(current);
      final prefs = File('${current.path}/shared_preferences.json');
      expect(await prefs.readAsString(), '{"language":"ua"}');
      await prefs.writeAsString('{}');
      await migrateWindowsPreferences(current);
      expect(await prefs.readAsString(), '{}');

      repo = VaultRepository(
        directory: current,
        legacyDirectory: old,
        store: store,
      );
      expect(await repo.exists(), isTrue);
      expect(
        await open(
          confirm: (reason, _, _) async {
            expect(reason, VaultReview.unverified);
            return false;
          },
        ),
        isNull,
      );
      expect(await target.exists(), isFalse);
      expect(store.active, isNull);
      final copied =
          (await open(
            confirm: (reason, _, _) async => reason == VaultReview.unverified,
          ))!;
      expect(await target.readAsBytes(), bytes);
      await repo.save(copied);
      expect(await before.readRaw(), bytes);
      expect((await open())!.revision, 2);

      // Loss of the device record cannot silently establish a new baseline.
      store.active = null;
      expect(
        await open(
          confirm: (reason, _, _) async {
            expect(reason, VaultReview.unverified);
            return false;
          },
        ),
        isNull,
      );
    },
  );

  test(
    'interruptions before and after the protected write recover deterministically',
    () async {
      final created = await repo.create(password);
      addTearDown(created.key.destroy);
      final original = await repo.readRaw();
      store.failWrites = true;
      await expectLater(
        repo.save(created),
        throwsA(isA<RevisionStoreException>()),
      );
      expect(await target.readAsBytes(), original);
      store.failWrites = false;
      expect((await open())!.revision, 1);

      final pending = File('${target.path}.tmp');
      final next = await created.key.encrypt(created.vault, 2);
      await pending.writeAsBytes(next);
      store.active = (
        id: created.stamp.id,
        revision: 2,
        digest: await vaultDigest(next),
      );
      expect((await open())!.revision, 2);
      expect(await pending.exists(), isFalse);
      expect(await target.readAsBytes(), next);
      await pending.writeAsBytes(original);
      expect((await open())!.revision, 2);
      expect(await pending.exists(), isFalse);
    },
  );
}
