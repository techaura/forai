import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:cryptography/cryptography.dart'
    show SecretBoxAuthenticationError;

import '../crypto/kwv1_crypto.dart';
import '../crypto/kwv2_crypto.dart';
import '../formats/kwv2.dart';
import 'revision_store.dart';
import 'vault.dart';
import 'vault_files.dart';
import 'vault_removal.dart';

enum VaultReview { unverified, replacement, rollback, conflict }

typedef ConfirmVault =
    Future<bool> Function(VaultReview reason, int incoming, int? previous);

class OpenedVault {
  final Vault vault;
  final VaultStamp stamp;
  final Kwv2Key key;

  const OpenedVault(this.vault, this.stamp, this.key);

  int get revision => stamp.revision;
}

class VaultRepository {
  static const String localFileName = VaultFiles.fileName;
  final Directory? directory;
  final Directory? legacyDirectory;
  final RevisionStore _store;
  bool _inProgress = false;

  VaultRepository({this.directory, this.legacyDirectory, RevisionStore? store})
    : _store = store ?? DeviceRevisionStore();

  Future<bool> exists() =>
      _exclusive((files) async => await files.source() != null);

  Future<Uint8List> readRaw({OpenedVault? opened}) => _exclusive((files) async {
    final raw = await files.read();
    if (opened != null) await _checkSession(opened, raw);
    return raw;
  });

  Future<VaultRemovalPlan> reviewRemoval({OpenedVault? opened}) =>
      _exclusive((files) async {
        final plan = await VaultRemovalPlan.inspect(files);
        if (opened != null &&
            (await _store.read() != opened.stamp ||
                plan.currentDigest != opened.stamp.digest)) {
          throw const RevisionStoreException();
        }
        return plan;
      }, recover: false);

  Future<void> removeLocalVault(
    VaultRemovalPlan plan, {
    required bool includeLegacy,
  }) => _exclusive(
    (files) => plan.execute(files, includeLegacy: includeLegacy),
    recover: false,
  );

  Future<T> _exclusive<T>(
    Future<T> Function(VaultFiles) operation, {
    bool recover = true,
  }) async {
    if (_inProgress) throw StateError('Vault operation already in progress');
    _inProgress = true;
    try {
      final files = await VaultFiles.locate(
        _store,
        directory: directory,
        legacyDirectory: legacyDirectory,
      );
      return await files.locked(operation, recover: recover);
    } finally {
      _inProgress = false;
    }
  }

  Future<void> _checkSession(OpenedVault opened, Uint8List raw) async {
    if (await _store.read() != opened.stamp ||
        await vaultDigest(raw) != opened.stamp.digest) {
      throw const RevisionStoreException();
    }
  }

  Future<OpenedVault> create(String password) => _exclusive((files) async {
    if (await files.source() != null) {
      throw StateError('Local vault already exists');
    }
    return _writeWithNewKey(
      files,
      Vault.empty(),
      1,
      password,
      await _store.read(),
    );
  });

  /// Both review and password migration may be cancelled without replacing
  /// either the local file or its trusted revision.
  Future<OpenedVault?> open({
    required String password,
    required Future<String?> Function() requestMigration,
    required ConfirmVault confirm,
    Uint8List? imported,
  }) => _exclusive((files) async {
    final raw =
        imported == null ? await files.read() : Uint8List.fromList(imported);
    if (raw.length >= 4 && String.fromCharCodes(raw, 0, 4) == 'KWV1') {
      final legacy = await Kwv1Crypto.decrypt(raw, password);
      final active = await _store.read();
      final revision = legacy.container.revision;
      // KWV1 lacks an authenticated vault ID. Treat it as a different wallet.
      if (active != null &&
          !await confirm(VaultReview.replacement, revision, active.revision)) {
        return null;
      }
      final newPassword = await requestMigration();
      if (newPassword == null) return null;
      return _writeWithNewKey(
        files,
        legacy.vault,
        revision,
        newPassword,
        active,
      );
    }

    final container = Kwv2Container.parse(raw);
    final key = await Kwv2Key.unlock(container, password);
    var accepted = false;
    try {
      final vault = await key.decrypt(container);
      final active = await _store.read();
      final id = base64Url.encode(container.vaultId);
      final known = active?.id == id ? active : await _store.read(id);
      final incoming = container.revision;
      final digest = await vaultDigest(raw);
      VaultReview? reason;
      if (known != null && incoming < known.revision) {
        reason = VaultReview.rollback;
      } else if (known != null &&
          incoming == known.revision &&
          digest != known.digest) {
        reason = VaultReview.conflict;
      } else if (active == null) {
        reason = VaultReview.unverified;
      } else if (id != active.id) {
        reason = VaultReview.replacement;
      }
      if (reason != null &&
          !await confirm(
            reason,
            incoming,
            known?.revision ?? active?.revision,
          )) {
        return null;
      }

      final OpenedVault result;
      if (reason == VaultReview.rollback || reason == VaultReview.conflict) {
        final next = known!.revision + 1;
        final restored = await key.encrypt(vault, next);
        result = await _commit(files, vault, key, restored, active);
      } else {
        final stamp = (id: id, revision: incoming, digest: digest);
        await files.commit(
          raw,
          stamp,
          active,
          replaceFile: imported != null || !await files.target.exists(),
        );
        result = OpenedVault(vault, stamp, key);
      }
      accepted = true;
      return result;
    } finally {
      if (!accepted) key.destroy();
    }
  });

  Future<OpenedVault> changePassword(
    OpenedVault opened,
    String currentPassword,
    String newPassword,
  ) => _exclusive((files) async {
    await _checkSession(opened, await files.read());
    if (!await opened.key.matches(currentPassword)) {
      throw SecretBoxAuthenticationError();
    }
    return _writeWithNewKey(
      files,
      opened.vault,
      opened.revision + 1,
      newPassword,
      opened.stamp,
      previous: opened.key,
    );
  });

  Future<OpenedVault> _writeWithNewKey(
    VaultFiles files,
    Vault vault,
    int revision,
    String password,
    VaultStamp? active, {
    Kwv2Key? previous,
  }) async {
    final key = await Kwv2Key.create(password, previous: previous);
    try {
      final raw = await key.encrypt(vault, revision);
      // Verify that the new file opens using only its header and password.
      final container = Kwv2Container.parse(raw);
      final checkKey = await Kwv2Key.unlock(container, password);
      try {
        final checked = await checkKey.decrypt(container);
        if (container.revision != revision ||
            !const DeepCollectionEquality().equals(
              checked.toJson(),
              vault.toJson(),
            )) {
          throw StateError('Vault verification failed');
        }
      } finally {
        checkKey.destroy();
      }
      return await _commit(files, vault, key, raw, active);
    } catch (_) {
      key.destroy();
      rethrow;
    }
  }

  Future<OpenedVault> _commit(
    VaultFiles files,
    Vault vault,
    Kwv2Key key,
    Uint8List raw,
    VaultStamp? active,
  ) async {
    final container = Kwv2Container.parse(raw);
    final stamp = (
      id: base64Url.encode(container.vaultId),
      revision: container.revision,
      digest: await vaultDigest(raw),
    );
    await files.commit(raw, stamp, active, replaceFile: true);
    return OpenedVault(vault, stamp, key);
  }

  Future<OpenedVault> save(OpenedVault opened) => _exclusive((files) async {
    await _checkSession(opened, await files.read());
    final vault = opened.vault;
    final before = vault.updatedAt;
    vault.updatedAt = DateTime.now().toUtc().toIso8601String();
    try {
      final raw = await opened.key.encrypt(vault, opened.revision + 1);
      return await _commit(files, vault, opened.key, raw, opened.stamp);
    } catch (_) {
      vault.updatedAt = before;
      rethrow;
    }
  });
}
