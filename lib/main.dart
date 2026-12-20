import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'core/vault/revision_store.dart';
import 'core/vault/vault_files.dart';
import 'core/vault/vault_repository.dart';
import 'services/app_preferences.dart';
import 'services/clipboard_service.dart';
import 'services/language_service.dart';
import 'services/settings_service.dart';
import 'ui/app.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();

  final AppPreferences preferences;
  try {
    preferences =
        Platform.isWindows
            ? await AppPreferences.forWindowsExecutable(
              File(Platform.resolvedExecutable),
              arguments: arguments,
            )
            : AppPreferences();
  } on IOException {
    _showPortableError(
      'Cannot access userdata. Check that the drive is connected and writable.',
    );
    return;
  } on FormatException {
    _showPortableError(
      'Cannot read userdata/settings.json. Check the file and restart WalletWally.',
    );
    return;
  }

  if (Platform.isWindows && !preferences.isPortable) {
    await migrateWindowsPreferences(await getApplicationSupportDirectory());
  }

  final languageService = LanguageService(preferences: preferences);
  final settingsService = SettingsService(preferences: preferences);

  await languageService.load();
  await settingsService.load();

  ClipboardService.initialize(settingsService);

  runApp(
    WalletWallyApp(
      repository: VaultRepository(
        directory: preferences.portableDirectory,
        store: DeviceRevisionStore(portable: preferences.isPortable),
      ),
      languageService: languageService,
      settingsService: settingsService,
    ),
  );
}

void _showPortableError(String message) {
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: Scaffold(
        appBar: AppBar(title: const Text('WalletWally Portable')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(message),
          ),
        ),
      ),
    ),
  );
}
