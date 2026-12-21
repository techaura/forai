import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class KeyboardHost {
  final String id;
  final String name;
  final bool connected;

  const KeyboardHost(this.id, this.name, this.connected);
}

abstract final class BluetoothKeyboard {
  static const channel = MethodChannel('com.steppefort.walletwally/keyboard');
  static const serviceName = 'Steppefort Bluetooth Keyboard';
  static const sample = 'Ab3@-_.!?';
  // Keep the user's choice across fields in this process only.
  static bool windowsCodes = true;
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  // Indices correspond to keyboard usages 4..56. Leave control keys and
  // non-US # unassigned. Modifier 2 is left Shift.
  static const _plain =
      "abcdefghijklmnopqrstuvwxyz1234567890\x00\x00\x00\x00 -=[]\\\x00;'\x60,./";
  static const _shift =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZ!@#\$%^&*()\x00\x00\x00\x00\x00_+{}|\x00:"~<>?';

  static bool canType(String text) =>
      text.isNotEmpty &&
      text.length <= 256 &&
      text.codeUnits.every((c) => c >= 32 && c <= 126);

  @visibleForTesting
  static Uint8List encodeWindows(String text) {
    if (!canType(text)) {
      throw const FormatException('Unsupported keyboard input');
    }
    // Four USB keypad usages per character. The leading zero selects
    // Windows decimal codes. E.g. A = Left Alt + keypad 0 0 6 5.
    final keys = Uint8List(text.length * 4);
    for (var i = 0; i < text.length; i++) {
      var value = text.codeUnitAt(i);
      for (var pos = 3; pos >= 0; pos--) {
        final digit = value % 10;
        keys[4 * i + pos] = digit == 0 ? 0x62 : 0x58 + digit;
        value ~/= 10;
      }
    }
    return keys;
  }

  @visibleForTesting
  static Uint8List encode(String text) {
    if (!canType(text)) {
      throw const FormatException('Unsupported keyboard input');
    }
    final bytes = Uint8List(text.length * 2);
    for (var i = 0; i < text.length; i++) {
      final code = _plain.indexOf(text[i]);
      if (code >= 0) {
        bytes[2 * i + 1] = code + 4;
      } else {
        bytes[2 * i] = 2;
        bytes[2 * i + 1] = _shift.indexOf(text[i]) + 4;
      }
    }
    return bytes;
  }

  static Future<List<KeyboardHost>> devices() async {
    final values = await channel.invokeListMethod<Object?>('devices');
    return [
      for (final item in values!.cast<Map>())
        KeyboardHost(
          item['id'] as String,
          item['name'] as String,
          item['connected'] as bool,
        ),
    ];
  }

  static Future<void> connect(String id) =>
      channel.invokeMethod<void>('connect', {'id': id});

  static Future<String> prepare() async =>
      await channel.invokeMethod<String>('prepare') ?? '';

  static Future<int> discover({required bool rename}) async =>
      await channel.invokeMethod<int>('discover', {'rename': rename}) ?? 0;

  static Future<void> send(String id, String value) async {
    final keys = windowsCodes ? encodeWindows(value) : encode(value);
    try {
      await channel.invokeMethod<void>('send', {
        'id': id,
        'keys': keys,
        'windowsCodes': windowsCodes,
      });
    } finally {
      keys.fillRange(0, keys.length, 0);
    }
  }

  static Future<void> close() async {
    if (!supported) return;
    try {
      await channel.invokeMethod<void>('close');
    } on MissingPluginException {
      // No Android engine attached.
    } on PlatformException {
      // The Activity also closes the profile in onPause and onDestroy.
    }
  }
}
