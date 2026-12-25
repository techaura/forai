import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';

import 'revision_store.dart';

Future<String> vaultDigest(Uint8List bytes) async =>
    base64Url.encode((await Sha256().hash(bytes)).bytes);

File _file(Directory directory, String name) =>
    File('${directory.path}${Platform.pathSeparator}$name');

Directory _oldDirectory(Directory current) =>
    Directory('${current.parent.path}${Platform.pathSeparator}ProductName');

/// Called before shared_preferences loads the user's language and lock policy.
Future<void> migrateWindowsPreferences(Directory current) async {
  const name = 'shared_preferences.json';
  final target = _file(current, name);
  final old = _file(_oldDirectory(current), name);
  if (!await target.exists() && await old.exists()) {
    await current.create(recursive: true);
    final temp = await old.copy('${target.path}.tmp');
    await temp.rename(target.path);
  }
}

class VaultFiles {
  static const fileName = 'vault.kwvault';
  final File target;
  final File? legacy;
  final RevisionStore store;

  VaultFiles._(this.target, this.legacy, this.store);

  static Future<VaultFiles> locate(
    RevisionStore store, {
    Directory? directory,
    Directory? legacyDirectory,
  }) async {
    final current = directory ?? await getApplicationSupportDirectory();
    await current.create(recursive: true);
    if (directory == null && Platform.isWindows) {
      legacyDirectory = _oldDirectory(current);
    }
    return VaultFiles._(
      _file(current, fileName),
      legacyDirectory == null ? null : _file(legacyDirectory, fileName),
      store,
    );
  }

  File get _pending => File('${target.path}.tmp');
  File get _backup => File('${target.path}.bak');

  Future<T> locked<T>(
    Future<T> Function(VaultFiles) action, {
    bool recover = true,
  }) async {
    final lock = await File('${target.path}.lock').open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.exclusive);
      if (recover) await _recover();
      return await action(this);
    } finally {
      await lock.close();
    }
  }

  Future<File?> source() async {
    if (await target.exists()) return target;
    final old = legacy;
    if (old == null) return null;
    if (await old.exists()) return old;
    final backup = File('${old.path}.bak');
    return await backup.exists() ? backup : null;
  }

  Future<Uint8List> read() async {
    final file = await source();
    if (file == null) {
      throw const FileSystemException('Local KeyWallet vault does not exist');
    }
    return file.readAsBytes();
  }

  // A verified, flushed file and its trusted digest form the commit record.
  // Never publish an uncommitted temp file after a crash.
  Future<void> _recover() async {
    if (await _pending.exists()) {
      final active = await store.read();
      if (active != null &&
          await vaultDigest(await _pending.readAsBytes()) == active.digest) {
        await _pending.rename(target.path);
      } else {
        await _pending.delete();
      }
    }
    if (!await target.exists() && await _backup.exists()) {
      await _backup.rename(target.path);
    }
  }

  Future<void> commit(
    Uint8List bytes,
    VaultStamp stamp,
    VaultStamp? active, {
    required bool replaceFile,
  }) async {
    if (replaceFile) {
      await _pending.writeAsBytes(bytes, flush: true);
      if (await vaultDigest(await _pending.readAsBytes()) != stamp.digest) {
        throw const FileSystemException('Vault write verification failed');
      }
    }
    if (active != null && active.id != stamp.id) {
      await store.write(active, history: true);
    }
    if (active != stamp) await store.write(stamp);
    if (replaceFile) await _pending.rename(target.path);
  }
}
