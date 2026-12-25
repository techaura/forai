import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/vault/revision_store.dart';
import 'package:keywallet_multios/core/vault/vault_repository.dart';
import 'package:keywallet_multios/services/app_preferences.dart';
import 'package:keywallet_multios/services/language_service.dart';
import 'package:keywallet_multios/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_revision_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory bundle;
  late File executable;
  late File flag;
  late File settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'flutter.language_code': 'en',
      'flutter.auto_lock_seconds': 3600,
    });
    root = await Directory.systemTemp.createTemp('wallet-portable-');
    addTearDown(() => root.delete(recursive: true));
    bundle = await Directory('${root.path}/USB носитель 1').create();
    executable = File('${bundle.path}/WalletWally.exe');
    flag = File('${bundle.path}/portable.flag');
    settings = File('${bundle.path}/userdata/settings.json');
  });

  test(
    'installed launcher uses the profile even next to portable data',
    () async {
      final runner = File('${root.path}/temporary/WalletWally.runtime.exe');
      await flag.create();
      final prefs = await AppPreferences.forWindowsExecutable(
        runner,
        arguments: ['--installed'],
      );
      expect(prefs.isPortable, isFalse);
      expect(await prefs.read<int>('auto_lock_seconds'), 3600);
      expect(await settings.exists(), isFalse);
    },
  );

  test('signed bundle keeps userdata beside the outer executable', () async {
    final runner = File('${root.path}/temporary/WalletWally.runtime.exe');
    final prefs = await AppPreferences.forWindowsExecutable(
      runner,
      arguments: [executable.path],
    );
    expect(prefs.isPortable, isTrue);
    expect(await settings.exists(), isTrue);
    expect(await runner.parent.exists(), isFalse);
    for (final args in [
      <String>[],
      ['relative.exe'],
      ['a', 'b'],
    ]) {
      await expectLater(
        AppPreferences.forWindowsExecutable(runner, arguments: args),
        throwsA(isA<FileSystemException>()),
      );
    }
    expect(
      (await AppPreferences.forWindowsExecutable(
        executable,
        arguments: [executable.path],
      )).isPortable,
      isFalse,
    );
  });

  test(
    'only the flag next to the executable selects portable storage',
    () async {
      await File('${root.path}/portable.flag').create();
      final installed = await AppPreferences.forWindowsExecutable(executable);
      expect(installed.isPortable, isFalse);
      expect(await installed.read<int>('auto_lock_seconds'), 3600);
      expect(await settings.parent.exists(), isFalse);

      await flag.create();
      final portable = await AppPreferences.forWindowsExecutable(executable);
      expect(portable.isPortable, isTrue);
      expect(await settings.exists(), isTrue);
      expect(await portable.read<String>('language_code'), isNull);
      final language = LanguageService(preferences: portable);
      await language.load();
      expect(language.productName, 'WalletWally Portable');
      final timers = SettingsService(preferences: portable);
      await timers.load();
      expect(timers.autoLockSeconds, SettingsService.defaultAutoLockSeconds);
      await Future.wait([
        language.setLanguage('de'),
        timers.setAutoLockSeconds(300),
        timers.setClipboardClearSeconds(30),
      ]);
      expect(jsonDecode(await settings.readAsString()), {
        'language_code': 'de',
        'auto_lock_seconds': 300,
        'clipboard_clear_seconds': 30,
      });
      expect(await installed.read<String>('language_code'), 'en');
      expect(await installed.read<int>('auto_lock_seconds'), 3600);
      await flag.delete();
      expect(
        (await AppPreferences.forWindowsExecutable(executable)).isPortable,
        isFalse,
      );
      expect(await settings.exists(), isTrue);
    },
  );

  test(
    'moving the folder carries settings, vault and local revision checks',
    () async {
      await flag.create();
      final prefs = await AppPreferences.forWindowsExecutable(executable);
      await prefs.write('language_code', 'fr');
      final firstDevice = DeviceRevisionStore(
        portableDirectory: prefs.portableDirectory,
      );
      final repo = VaultRepository(
        directory: prefs.portableDirectory,
        store: firstDevice,
      );
      const password = 'copper mint winter star';
      final opened = await repo.create(password);
      final oldCopy = await repo.readRaw();
      opened.vault.root.name = 'portable test';
      final saved = await repo.save(opened);
      saved.key.destroy();

      final moved = await bundle.rename('${root.path}/another drive');
      final relocated = await AppPreferences.forWindowsExecutable(
        File('${moved.path}/WalletWally.exe'),
      );
      expect(await relocated.read<String>('language_code'), 'fr');
      final secondDevice = DeviceRevisionStore(
        portableDirectory: relocated.portableDirectory,
      );
      final other = VaultRepository(
        directory: relocated.portableDirectory,
        store: secondDevice,
      );
      final accepted =
          (await other.open(
            password: password,
            requestMigration: () async => fail('Unexpected migration'),
            confirm: unexpectedReview,
          ))!;
      expect(accepted.vault.root.name, 'portable test');
      expect(await secondDevice.read(), saved.stamp);
      accepted.key.destroy();
      await File('${moved.path}/userdata/vault.kwvault').writeAsBytes(oldCopy);
      final cancelled = await other.open(
        password: password,
        requestMigration: () async => fail('Unexpected migration'),
        confirm: (reason, _, _) async {
          expect(reason, VaultReview.rollback);
          return false;
        },
      );
      expect(cancelled, isNull);
      expect(await secondDevice.read(), saved.stamp);
      await secondDevice.write(opened.stamp, history: true);
      expect(await secondDevice.read(opened.stamp.id), opened.stamp);
      expect(await secondDevice.read(), saved.stamp);
      final active = File('${moved.path}/userdata/revision-active.json');
      await active.writeAsString('invalid');
      await expectLater(
        secondDevice.read(),
        throwsA(isA<RevisionStoreException>()),
      );
    },
  );

  test(
    'unavailable and malformed portable settings never fall back to the profile',
    () async {
      await flag.create();
      await File(settings.parent.path).create();
      await expectLater(
        AppPreferences.forWindowsExecutable(executable),
        throwsA(isA<FileSystemException>()),
      );
      await File(settings.parent.path).delete();
      await settings.parent.create();
      await settings.writeAsString('invalid');
      await expectLater(
        AppPreferences.forWindowsExecutable(executable),
        throwsFormatException,
      );
      expect(await settings.readAsString(), 'invalid');
      await settings.writeAsString('{}');
      final portable = await AppPreferences.forWindowsExecutable(executable);
      final timers = SettingsService(preferences: portable);
      await timers.load();
      await Directory('${settings.path}.tmp').create();
      await expectLater(
        timers.setAutoLockSeconds(300),
        throwsA(isA<FileSystemException>()),
      );
      expect(timers.autoLockSeconds, SettingsService.defaultAutoLockSeconds);
      expect(await settings.readAsString(), '{}');
      expect(await AppPreferences().read<int>('auto_lock_seconds'), 3600);
    },
  );
}
