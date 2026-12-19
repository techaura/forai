import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:cryptography/cryptography.dart'
    show SecretBoxAuthenticationError;
import 'package:path_provider/path_provider.dart';

import '../crypto/kwv1_crypto.dart';
import '../crypto/kwv2_crypto.dart';
import '../formats/kwv2.dart';
import 'vault.dart';

class OpenedVault {
  final Vault vault;
  final int revision;
  final Kwv2Key key;

  const OpenedVault(this.vault, this.revision, this.key);
}

class VaultRepository {
  static const String localFileName = 'vault.kwvault';
  final Directory? directory;
  bool _inProgress = false;

  VaultRepository({this.directory});

  Future<File> _vaultFile() async {
    final dir = directory ?? await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final target = File('${dir.path}${Platform.pathSeparator}$localFileName');
    final backup = File('${target.path}.bak');
    if (!await target.exists() && await backup.exists()) {
      await backup.rename(target.path);
    }
    return target;
  }

  Future<bool> exists() async => (await _vaultFile()).exists();

  Future<Uint8List> readRaw() async {
    final file = await _vaultFile();
    if (!await file.exists()) {
      throw const FileSystemException('Local KeyWallet vault does not exist');
    }
    return file.readAsBytes();
  }

  // A lock followed by an immediate unlock must not race an earlier commit.
  Future<T> _exclusive<T>(Future<T> Function() operation) async {
    if (_inProgress) throw StateError('Vault operation already in progress');
    _inProgress = true;
    try {
      return await operation();
    } finally {
      _inProgress = false;
    }
  }

  Future<OpenedVault> create(String password) => _exclusive(() async {
    if (await exists()) throw StateError('Local vault already exists');
    return _writeWithNewKey(Vault.empty(), 1, password);
  });

  /// A null migration password cancels the operation, including an import.
  /// The prompt is shown only after authenticating the legacy vault.
  Future<OpenedVault?> open({
    required String password,
    required Future<String?> Function() requestMigration,
    Uint8List? imported,
  }) => _exclusive(() async {
    final raw =
        imported == null ? await readRaw() : Uint8List.fromList(imported);
    if (raw.length >= 4 && String.fromCharCodes(raw, 0, 4) == 'KWV1') {
      final legacy = await Kwv1Crypto.decrypt(raw, password);
      final newPassword = await requestMigration();
      if (newPassword == null) return null;
      return _writeWithNewKey(
        legacy.vault,
        legacy.container.revision,
        newPassword,
      );
    }

    final container = Kwv2Container.parse(raw);
    final key = await Kwv2Key.unlock(container, password);
    try {
      final vault = await key.decrypt(container);
      if (imported != null) await _writeRawSafely(raw);
      return OpenedVault(vault, container.revision, key);
    } catch (_) {
      key.destroy();
      rethrow;
    }
  });

  Future<OpenedVault> changePassword(
    OpenedVault opened,
    String currentPassword,
    String newPassword,
  ) => _exclusive(() async {
    if (!await opened.key.matches(currentPassword)) {
      throw SecretBoxAuthenticationError();
    }
    return _writeWithNewKey(
      opened.vault,
      opened.revision + 1,
      newPassword,
      previous: opened.key,
    );
  });

  Future<OpenedVault> _writeWithNewKey(
    Vault vault,
    int revision,
    String password, {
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
      await _writeRawSafely(raw);
      return OpenedVault(vault, revision, key);
    } catch (_) {
      key.destroy();
      rethrow;
    }
  }

  Future<OpenedVault> save(OpenedVault opened) => _exclusive(() async {
    final revision = opened.revision + 1;
    final vault = opened.vault;
    final before = vault.updatedAt;
    vault.updatedAt = DateTime.now().toUtc().toIso8601String();
    try {
      final raw = await opened.key.encrypt(vault, revision);
      await _writeRawSafely(raw);
      return OpenedVault(vault, revision, opened.key);
    } catch (_) {
      vault.updatedAt = before;
      rethrow;
    }
  });

  Future<void> _writeRawSafely(Uint8List bytes) async {
    final target = await _vaultFile();
    final temp = File('${target.path}.tmp');
    final backup = File('${target.path}.bak');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      if (!const ListEquality<int>().equals(await temp.readAsBytes(), bytes)) {
        throw const FileSystemException('Vault write verification failed');
      }
      if (await target.exists()) {
        await target.rename(backup.path);
      }
      try {
        await temp.rename(target.path);
      } catch (_) {
        if (await backup.exists() && !await target.exists()) {
          await backup.rename(target.path);
        }
        rethrow;
      }
    } finally {
      // After a successful rename the new password is already in effect.
      // Cleanup errors must not make a committed change look like a failure.
      try {
        if (await temp.exists()) await temp.delete();
        if (await target.exists() && await backup.exists()) {
          await backup.delete();
        }
      } on FileSystemException {
        // A subsequent write can replace stale files.
      }
    }
  }
}
