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
  final reviewRemoval =
      Platform.isWindows &&
      arguments.length == 2 &&
      arguments.first == '--installed' &&
      arguments.last == '--review-vault-removal';

  final AppPreferences preferences;
  try {
    preferences =
        Platform.isWindows
            ? await AppPreferences.forWindowsExecutable(
              File(Platform.resolvedExecutable),
              arguments: reviewRemoval ? const ['--installed'] : arguments,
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

  if (Platform.isWindows && !preferences.isPortable && !reviewRemoval) {
    await migrateWindowsPreferences(await getApplicationSupportDirectory());
  }

  final languageService = LanguageService(preferences: preferences);
  final settingsService = SettingsService(preferences: preferences);

  await languageService.load();
  if (!reviewRemoval) {
    await settingsService.load();
    ClipboardService.initialize(settingsService);
  }

  runApp(
    WalletWallyApp(
      reviewRemovalOnly: reviewRemoval,
      repository: VaultRepository(
        directory: preferences.portableDirectory,
        store: DeviceRevisionStore(
          portableDirectory: preferences.portableDirectory,
        ),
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
