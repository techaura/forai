import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'core/vault/vault_files.dart';
import 'services/clipboard_service.dart';
import 'services/language_service.dart';
import 'services/settings_service.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isWindows) {
    await migrateWindowsPreferences(await getApplicationSupportDirectory());
  }

  final languageService = LanguageService();
  final settingsService = SettingsService();

  await languageService.load();
  await settingsService.load();

  ClipboardService.initialize(settingsService);

  runApp(
    WalletWallyApp(
      languageService: languageService,
      settingsService: settingsService,
    ),
  );
}
