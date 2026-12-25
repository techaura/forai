import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:win32/win32.dart' as win;

typedef VaultStamp = ({String id, int revision, String digest});

class RevisionStoreException implements Exception {
  const RevisionStoreException();

  @override
  String toString() => 'Could not verify local vault history';
}

/// Keep the active binding in one record. When switching wallets, retain
/// the last accepted version of the previous wallet for subsequent imports.
abstract interface class RevisionStore {
  Future<VaultStamp?> read([String? id]);
  Future<void> write(VaultStamp stamp, {bool history = false});
  Future<void> forgetActive();
}

class DeviceRevisionStore implements RevisionStore {
  final Directory? portableDirectory;

  DeviceRevisionStore({this.portableDirectory});

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      storageNamespace: 'walletwally_revisions',
    ),
  );

  String _name(String? id) => 'com.steppefort.WalletWally.v1.${id ?? 'active'}';

  // Portable metadata travels with the vault. It detects a stale vault file
  // but cannot detect rollback of the entire medium. VaultFiles holds the lock.
  File _portableFile(String? id) {
    var name = 'active';
    if (id != null) {
      final bytes = base64Url.decode(id);
      if (bytes.length != 16) throw const RevisionStoreException();
      name = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    }
    return File.fromUri(portableDirectory!.uri.resolve('revision-$name.json'));
  }

  Future<String?> _readPortable(String? id) async {
    final file = _portableFile(id);
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      return null;
    }
    return file.readAsString();
  }

  @override
  Future<VaultStamp?> read([String? id]) async {
    try {
      final name = _name(id);
      final raw =
          portableDirectory != null
              ? await _readPortable(id)
              : Platform.isWindows
              ? _readCredential(name)
              : await _storage.read(key: name);
      if (raw == null) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final stamp = (
        id: data['id'] as String,
        revision: data['revision'] as int,
        digest: data['digest'] as String,
      );
      if (stamp.revision < 0 ||
          (id != null && id != stamp.id) ||
          base64Url.decode(stamp.id).length != 16 ||
          base64Url.decode(stamp.digest).length != 32) {
        throw const RevisionStoreException();
      }
      return stamp;
    } catch (_) {
      // Invalid state or an inaccessible keychain is not a first launch.
      throw const RevisionStoreException();
    }
  }

  @override
  Future<void> write(VaultStamp stamp, {bool history = false}) async {
    final name = _name(history ? stamp.id : null);
    final raw = jsonEncode({
      'id': stamp.id,
      'revision': stamp.revision,
      'digest': stamp.digest,
    });
    try {
      if (portableDirectory != null) {
        final file = _portableFile(history ? stamp.id : null);
        final pending = File('${file.path}.tmp');
        await pending.writeAsString(raw, flush: true);
        if (await pending.readAsString() != raw) {
          throw const RevisionStoreException();
        }
        await pending.rename(file.path);
      } else if (Platform.isWindows) {
        _writeCredential(name, raw);
      } else {
        await _storage.write(key: name, value: raw);
      }
    } catch (_) {
      throw const RevisionStoreException();
    }
  }

  @override
  Future<void> forgetActive() async {
    // Keep the rollback history of unrelated imported vaults.
    final active = await read();
    for (final id in <String?>[if (active != null) active.id, null]) {
      if (portableDirectory != null) {
        final marker = _portableFile(id);
        for (final file in [marker, File('${marker.path}.tmp')]) {
          if (await file.exists()) await file.delete();
        }
      } else if (Platform.isWindows) {
        using((arena) {
          final result = win.CredDelete(
            _name(id).toPcwstr(allocator: arena),
            win.CRED_TYPE_GENERIC,
          );
          if (!result.value && result.error != win.ERROR_NOT_FOUND) {
            throw const RevisionStoreException();
          }
        });
      } else {
        await _storage.delete(key: _name(id));
      }
      if (await read(id) != null) throw const RevisionStoreException();
    }
  }

  // Store the record itself in Credential Manager. Restoring the complete
  // Roaming AppData directory must not also restore its revision history.
  String? _readCredential(String name) => using((arena) {
    final out = arena<Pointer<win.CREDENTIAL>>();
    final result = win.CredRead(
      name.toPcwstr(allocator: arena),
      win.CRED_TYPE_GENERIC,
      out,
    );
    if (!result.value) {
      if (result.error == win.ERROR_NOT_FOUND) return null;
      throw const RevisionStoreException();
    }
    try {
      final entry = out.value.ref;
      return utf8.decode(
        entry.CredentialBlob.asTypedList(entry.CredentialBlobSize),
      );
    } finally {
      win.CredFree(out.value);
    }
  });

  void _writeCredential(String name, String raw) => using((arena) {
    final bytes = utf8.encode(raw);
    final blob = arena<Uint8>(bytes.length);
    blob.asTypedList(bytes.length).setAll(0, bytes);
    final entry = arena<win.CREDENTIAL>();
    entry.ref
      ..TargetName = name.toPwstr(allocator: arena)
      ..Type = win.CRED_TYPE_GENERIC
      ..Persist = win.CRED_PERSIST_LOCAL_MACHINE
      ..CredentialBlobSize = bytes.length
      ..CredentialBlob = blob;
    if (!win.CredWrite(entry, 0).value) throw const RevisionStoreException();
  });
}
