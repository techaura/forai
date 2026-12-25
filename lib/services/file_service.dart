import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'external_ui_guard.dart';

class PickedVaultFile {
  final String name;
  final Uint8List bytes;

  const PickedVaultFile({required this.name, required this.bytes});
}

class PickedGenericFile {
  final String name;
  final Uint8List bytes;

  const PickedGenericFile({required this.name, required this.bytes});
}

class FileService {
  static const _channel = MethodChannel('com.steppefort.walletwally/session');

  // FilePicker.saveFile hands the bytes to the OS plugin before the dialog.
  // Resolve only the destination first so an expired session cannot write.
  static Future<Uri?> _save({
    required String fileName,
    required Uint8List bytes,
    required String dialogTitle,
    String mimeType = 'application/octet-stream',
    String? extension,
  }) async {
    final platform = defaultTargetPlatform;
    if (platform != TargetPlatform.android &&
        platform != TargetPlatform.windows) {
      return ExternalUiGuard.run(
        () => FilePicker.saveFile(
          dialogTitle: dialogTitle,
          fileName: fileName,
          bytes: bytes,
          mimeType: mimeType,
          type: extension == null ? FileType.any : FileType.custom,
          allowedExtensions: extension == null ? null : [extension],
        ),
      );
    }

    final generation = ExternalUiGuard.generation;
    final destination = await ExternalUiGuard.run(
      () => _channel.invokeMethod<String>('chooseExport', {
        'name': fileName.split(RegExp(r'[/\\]')).last,
        'title': dialogTitle,
        'mime': mimeType,
        'extension': extension,
      }),
    );
    if (destination == null || generation != ExternalUiGuard.generation) {
      return null;
    }
    if (destination.isEmpty) throw const FileSystemException('No destination');
    if (platform == TargetPlatform.windows) {
      final file = File(destination);
      // Keep any previous backup intact until the new copy is verified.
      final staging = await file.parent.createTemp('.walletwally-');
      final pending = File.fromUri(staging.uri.resolve('pending'));
      try {
        if (generation != ExternalUiGuard.generation) return null;
        await pending.writeAsBytes(bytes, flush: true);
        await verifyExport(pending.openRead(), bytes);
        if (generation != ExternalUiGuard.generation) return null;
        await pending.rename(file.path);
        return file.uri;
      } finally {
        if (await pending.exists()) await pending.delete();
        await staging.delete();
      }
    }
    final verified = await _channel.invokeMethod<bool>('writeExport', {
      'uri': destination,
      'bytes': bytes,
    });
    if (verified != true) throw const FileSystemException('Unverified export');
    if (generation != ExternalUiGuard.generation) return null;
    return Uri.parse(destination);
  }

  @visibleForTesting
  static Future<void> verifyExport(
    Stream<List<int>> chunks,
    Uint8List expected,
  ) async {
    var offset = 0;
    await for (final chunk in chunks) {
      for (final byte in chunk) {
        if (offset >= expected.length || expected[offset++] != byte) {
          throw const FileSystemException('Export mismatch');
        }
      }
    }
    if (offset != expected.length) {
      throw const FileSystemException('Incomplete export');
    }
  }

  static bool isVaultFileName(String name) =>
      name.toLowerCase().endsWith('.kwvault');

  static bool isModuleFileName(String name) =>
      name.toLowerCase().endsWith('.kwmodule');

  static Future<PickedGenericFile?> pickModule(String title) async {
    final file = await ExternalUiGuard.run(
      () => FilePicker.pickFile(
        dialogTitle: title,
        type: FileType.custom,
        allowedExtensions: const ['kwmodule'],
      ),
    );
    if (file == null) return null;
    return PickedGenericFile(name: file.name, bytes: await file.readAsBytes());
  }

  static Future<Uri?> saveModule(Uint8List bytes, String title) {
    return _save(
      dialogTitle: title,
      fileName: 'WalletWally-${DateTime.now().millisecondsSinceEpoch}.kwmodule',
      extension: 'kwmodule',
      bytes: bytes,
    );
  }

  static Future<PickedVaultFile?> pickVault({
    required String dialogTitle,
  }) async {
    final file = await ExternalUiGuard.run(
      () => FilePicker.pickFile(
        dialogTitle: dialogTitle,
        type: FileType.custom,
        allowedExtensions: const ['kwvault'],
      ),
    );
    if (file == null) return null;

    final bytes = await file.readAsBytes();
    return PickedVaultFile(name: file.name, bytes: bytes);
  }

  static Future<PickedGenericFile?> pickAnyFile({
    required String dialogTitle,
  }) async {
    final file = await ExternalUiGuard.run(
      () => FilePicker.pickFile(dialogTitle: dialogTitle, type: FileType.any),
    );
    if (file == null) return null;

    final bytes = await file.readAsBytes();
    return PickedGenericFile(name: file.name, bytes: bytes);
  }

  static Future<Uri?> saveVault(
    Uint8List bytes, {
    required String dialogTitle,
  }) {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final fileName =
        'WalletWally-'
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}.kwvault';

    return _save(
      dialogTitle: dialogTitle,
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/vnd.keywallet.vault',
      extension: 'kwvault',
    );
  }

  static Future<Uri?> saveArtifact({
    required String fileName,
    required Uint8List bytes,
    required String dialogTitle,
  }) {
    return _save(dialogTitle: dialogTitle, fileName: fileName, bytes: bytes);
  }
}
