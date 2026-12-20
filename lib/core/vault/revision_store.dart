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
}

class DeviceRevisionStore implements RevisionStore {
  final bool portable;

  DeviceRevisionStore({this.portable = false});

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      storageNamespace: 'walletwally_revisions',
    ),
  );

  String _name(String? id) {
    final namespace = portable ? 'WalletWally.Portable' : 'WalletWally';
    return 'com.steppefort.$namespace.v1.${id ?? 'active'}';
  }

  @override
  Future<VaultStamp?> read([String? id]) async {
    try {
      final name = _name(id);
      final raw =
          Platform.isWindows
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
      if (Platform.isWindows) {
        _writeCredential(name, raw);
      } else {
        await _storage.write(key: name, value: raw);
      }
    } catch (_) {
      throw const RevisionStoreException();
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
