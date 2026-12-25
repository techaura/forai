import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:cryptography/cryptography.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:win32/win32.dart' as win;

import 'vault_files.dart';

// Only local application files can enter a plan. Never accept a destination
// from a picker, a command line or the contents of an imported vault.
class VaultRemovalPlan {
  final String current;
  final String? legacy;
  final Map<String, String> _copies;
  final Map<String, String> _older;

  VaultRemovalPlan._(this.current, this.legacy, this._copies, this._older);

  String? get currentDigest => _copies[current];
  bool get hasCurrent => _copies.isNotEmpty;
  bool get hasLegacy => _older.isNotEmpty;
  Iterable<String> get paths => _copies.keys;
  Iterable<String> get legacyPaths => _older.keys;

  static Future<Map<String, String>> _snapshot(File? target) async {
    final result = <String, String>{};
    if (target == null) return result;
    if (await FileSystemEntity.isLink(target.parent.path)) {
      throw const FileSystemException('Linked vault directory');
    }
    // Remove recovery candidates first so they cannot resurrect the vault.
    for (final suffix in ['.tmp', '.bak', '']) {
      final path = target.path + suffix;
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.notFound) continue;
      if (type != FileSystemEntityType.file) {
        throw const FileSystemException('Unexpected vault entry');
      }
      final sink = Sha256().newHashSink();
      await File(path).openRead().forEach(sink.add);
      sink.close();
      result[path] = base64Url.encode((await sink.hash()).bytes);
    }
    return result;
  }

  static Future<VaultRemovalPlan> inspect(VaultFiles files) async =>
      VaultRemovalPlan._(
        files.target.path,
        files.legacy?.path,
        await _snapshot(files.target),
        await _snapshot(files.legacy),
      );

  Future<void> execute(VaultFiles files, {required bool includeLegacy}) async {
    if (files.target.path != current ||
        files.legacy?.path != legacy ||
        (!hasCurrent && !includeLegacy) ||
        (includeLegacy && !hasLegacy)) {
      throw StateError('Invalid removal scope');
    }
    Future<void> remove() async {
      const equality = MapEquality<String, String>();
      if (!equality.equals(_copies, await _snapshot(files.target)) ||
          (includeLegacy &&
              !equality.equals(_older, await _snapshot(files.legacy)))) {
        throw StateError('Vault changed during confirmation');
      }
      final selected = {if (includeLegacy) ..._older, ..._copies};
      for (final entry in selected.entries) {
        final path = entry.key;
        final digest = entry.value;
        if (Platform.isWindows) {
          await Isolate.run(() => _removeWindowsCopy(path, digest));
        } else if (Platform.isAndroid || Platform.isLinux) {
          const channel = MethodChannel('com.steppefort.walletwally/session');
          final ok = await channel.invokeMethod<bool>('removeLocalCopy', {
            'name': File(path).uri.pathSegments.last,
            'digest': base64Url.decode(digest),
          });
          if (ok != true) throw const FileSystemException('Removal failed');
        } else {
          throw UnsupportedError('Unsupported removal platform');
        }
        if (await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw const FileSystemException('Vault file remains');
        }
      }
      await files.store.forgetActive();
    }

    if (includeLegacy) {
      final old = await VaultFiles.locate(
        files.store,
        directory: files.legacy!.parent,
      );
      await old.locked((_) => remove(), recover: false);
    } else {
      await remove();
    }
  }
}

// Keep the same exclusive handle for identity checks, overwrite and deletion.
// A filesystem overwrite cannot guarantee physical erasure on flash media.
Future<void> _removeWindowsCopy(String path, String digest) async {
  const capacity = 64 * 1024;
  const failure = FileSystemException('Cannot remove local vault copy');
  final arena = Arena();
  try {
    final int access = win.GENERIC_READ | win.GENERIC_WRITE;
    final handle =
        win.CreateFile(
          path.toPcwstr(allocator: arena),
          access | win.DELETE,
          win.FILE_SHARE_NONE,
          null,
          win.OPEN_EXISTING,
          win.FILE_FLAG_OPEN_REPARSE_POINT,
          null,
        ).value;
    if (!handle.isValid) throw failure;
    try {
      final info = arena<win.BY_HANDLE_FILE_INFORMATION>();
      if (!win.GetFileInformationByHandle(handle, info).value ||
          info.ref.nNumberOfLinks != 1 ||
          (info.ref.dwFileAttributes & win.FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
        throw failure;
      }
      final length = (info.ref.nFileSizeHigh << 32) + info.ref.nFileSizeLow;
      final block = arena<Uint8>(capacity);
      final count = arena<Uint32>();
      final sink = Sha256().newHashSink();
      for (var offset = 0; offset < length; offset += capacity) {
        final n = min(capacity, length - offset);
        if (!win.ReadFile(handle, block, n, count, null).value ||
            count.value != n) {
          throw failure;
        }
        sink.add(Uint8List.fromList(block.asTypedList(n)));
      }
      sink.close();
      if (base64Url.encode((await sink.hash()).bytes) != digest ||
          !win.SetFilePointerEx(handle, 0, null, win.FILE_BEGIN).value) {
        throw failure;
      }
      final random = Random.secure();
      final bytes = block.asTypedList(capacity);
      for (var offset = 0; offset < length; offset += capacity) {
        final n = min(capacity, length - offset);
        for (var i = 0; i < n; i++) {
          bytes[i] = random.nextInt(256);
        }
        if (!win.WriteFile(handle, block, n, count, null).value ||
            count.value != n) {
          throw failure;
        }
      }
      if (!win.FlushFileBuffers(handle).value) throw failure;
      final disposition = arena<Uint8>()..value = 1;
      if (!win.SetFileInformationByHandle(
        handle,
        win.FileDispositionInfo,
        disposition,
        1,
      ).value) {
        throw failure;
      }
    } finally {
      handle.close();
    }
  } finally {
    arena.releaseAll();
  }
}
