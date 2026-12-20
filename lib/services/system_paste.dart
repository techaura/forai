import 'dart:io';

import 'package:flutter/services.dart';

import '../core/vault/password_entry.dart';

enum PasteAction { login, password, pair }

/// One explicit gesture, one foreground window. Never queue another paste.
class SystemPaste {
  static const _channel = MethodChannel('com.steppefort.walletwally/paste');
  static bool _active = false;

  static bool get supported => Platform.isWindows;

  static Future<bool> waitForHotkey() async =>
      await _channel.invokeMethod<bool>('waitForHotkey') ?? false;

  static Future<void> run({
    required PasswordEntry entry,
    required PasteAction action,
    required Future<bool> Function(String) confirm,
    required bool Function() stillSelected,
  }) async {
    if (_active || (action != PasteAction.password && entry.login.isEmpty)) {
      throw PlatformException(code: 'unavailable');
    }
    _active = true;
    try {
      final target = await _channel.invokeMethod<String>('prepare');
      if (target == null) {
        throw PlatformException(code: 'target');
      }
      if (!stillSelected() || !await confirm(target) || !stillSelected()) {
        return;
      }
      await _channel.invokeMethod<void>('activate');
      // Window activation and releasing Ctrl+Shift+F8 are asynchronous.
      // Require stable focus before touching the clipboard.
      var ready = 0;
      for (var attempt = 0; attempt < 30 && ready < 2; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        if (!stillSelected()) return;
        ready =
            await _channel.invokeMethod<bool>('ready') == true ? ready + 1 : 0;
      }
      if (ready < 2) throw PlatformException(code: 'focus');
      if (!stillSelected()) return;
      if (action != PasteAction.password) {
        await _channel.invokeMethod<void>('login', entry.login);
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      if (action == PasteAction.pair) {
        if (!stillSelected()) return;
        await _channel.invokeMethod<void>('tab');
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      if (action != PasteAction.login) {
        if (!stillSelected()) return;
        await _channel.invokeMethod<void>(
          action == PasteAction.pair ? 'pairPassword' : 'password',
          entry.password,
        );
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
    } finally {
      try {
        await _channel.invokeMethod<void>('finish');
      } finally {
        _active = false;
      }
    }
  }
}
