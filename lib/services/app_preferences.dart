import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// The startup choice is fixed for the lifetime of the process. Losing access
/// to a removable drive must never redirect settings or vaults to AppData.
class AppPreferences {
  final Directory? portableDirectory;
  Map<String, dynamic> _values = {};
  AppPreferences() : portableDirectory = null;
  AppPreferences._portable(this.portableDirectory);

  bool get isPortable => portableDirectory != null;

  static Future<AppPreferences> forWindowsExecutable(
    File executable, {
    List<String> arguments = const [],
  }) async {
    // The signed launchers supply a fixed mode, ignoring external arguments.
    // The temporary runner directory must never contain user data.
    final Uri folder;
    if (executable.uri.pathSegments.last.toLowerCase() ==
        'walletwally.runtime.exe') {
      if (arguments.length == 1 && arguments.single == '--installed') {
        return AppPreferences();
      }
      if (arguments.length != 1 || !File(arguments.single).isAbsolute) {
        throw const FileSystemException('Missing portable launcher path');
      }
      folder = File(arguments.single).parent.uri;
    } else {
      folder = executable.parent.uri;
      final flag = File.fromUri(folder.resolve('portable.flag'));
      if (!await flag.exists()) return AppPreferences();
    }

    final directory = Directory.fromUri(folder.resolve('userdata/'));
    await directory.create();
    final preferences = AppPreferences._portable(directory);
    await preferences._update();
    return preferences;
  }

  File get _file =>
      File.fromUri(portableDirectory!.uri.resolve('settings.json'));

  Future<Map<String, dynamic>> _readFile() async {
    final json = jsonDecode(await _file.readAsString());
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Invalid settings.json');
    }
    return json;
  }

  Future<T?> read<T>(String key) async {
    final value =
        isPortable
            ? _values[key]
            : (await SharedPreferences.getInstance()).get(key);
    return value is T ? value : null;
  }

  Future<void> write(String key, Object value) async {
    if (!isPortable) {
      final prefs = await SharedPreferences.getInstance();
      final saved = switch (value) {
        String text => await prefs.setString(key, text),
        int seconds => await prefs.setInt(key, seconds),
        _ => throw ArgumentError('Unsupported preference type'),
      };
      if (!saved) throw const FileSystemException('Cannot save preferences');
      return;
    }
    await _update(key: key, value: value);
  }

  // Serialise language and timer changes, including writes by other processes.
  Future<void> _update({String? key, Object? value}) async {
    final file = _file;
    final lock = await File('${file.path}.lock').open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.blockingExclusive);
      final exists = await file.exists();
      final settings = exists ? await _readFile() : <String, dynamic>{};
      if (key != null) settings[key] = value;
      if (!exists || key != null) {
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(jsonEncode(settings), flush: true);
        await temp.rename(file.path);
      }
      _values = settings;
    } finally {
      await lock.close();
    }
  }
}
