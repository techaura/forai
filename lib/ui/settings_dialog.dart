import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/language_service.dart';
import '../services/settings_service.dart';
import 'language_dropdown.dart';
import 'language_scope.dart';
import 'settings_scope.dart';

Future<void> showSettingsDialog(
  BuildContext context, {
  Future<void> Function()? onChangePassword,
  Future<void> Function()? onRemoveVault,
}) {
  return showDialog<void>(
    context: context,
    builder:
        (dialogContext) => _SettingsDialog(onChangePassword, onRemoveVault),
  );
}

class _SettingsDialog extends StatelessWidget {
  final Future<void> Function()? onChangePassword;

  final Future<void> Function()? onRemoveVault;
  const _SettingsDialog(this.onChangePassword, this.onRemoveVault);

  @override
  Widget build(BuildContext context) {
    final languageService = LanguageScope.of(context);
    final settingsService = SettingsScope.of(context);

    Future<void> save(Future<void> change) async {
      try {
        await change;
      } catch (_) {
        if (!context.mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        Navigator.of(context).pop();
        messenger.showSnackBar(
          SnackBar(content: Text(languageService.text('settings.saveFailed'))),
        );
      }
    }

    return AlertDialog(
      title: Text(languageService.text('settings.title')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LanguageDropdown(
                onSelected: (code) => save(languageService.setLanguage(code)),
              ),
              const SizedBox(height: 12),
              Text('${languageService.productName} Free 1.1.4'),
              if (defaultTargetPlatform == TargetPlatform.android)
                TextButton.icon(
                  icon: const Icon(Icons.privacy_tip_outlined),
                  label: Text(languageService.text('privacy.title')),
                  onPressed:
                      () => showDialog<void>(
                        context: context,
                        builder:
                            (context) => AlertDialog(
                              scrollable: true,
                              title: Text(
                                languageService.text('privacy.title'),
                              ),
                              content: Text(
                                'WalletWally · Steppefort Labs\n'
                                'steppefort.com@gmail.com\n\n'
                                '${languageService.text('privacy.body')}',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: Text(
                                    languageService.text('common.ok'),
                                  ),
                                ),
                              ],
                            ),
                      ),
                ),
              if (onChangePassword != null)
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onChangePassword!();
                  },
                  icon: const Icon(Icons.password),
                  label: Text(languageService.text('vault.changePassword')),
                ),
              const SizedBox(height: 24),
              Text(
                languageService.text('settings.clipboard'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: settingsService.clipboardClearSeconds,
                decoration: InputDecoration(
                  labelText: languageService.text(
                    'settings.clipboardClearPolicy',
                  ),
                  helperText: languageService.text('settings.clipboardHelp'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final seconds
                      in SettingsService.clipboardClearOptionsSeconds)
                    DropdownMenuItem<int>(
                      value: seconds,
                      child: Text(
                        _clipboardTimeoutLabel(languageService, seconds),
                      ),
                    ),
                ],
                onChanged: (seconds) async {
                  if (seconds == null) return;
                  await save(settingsService.setClipboardClearSeconds(seconds));
                },
              ),
              const SizedBox(height: 24),
              Text(
                languageService.text('settings.autoLock'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: settingsService.autoLockSeconds,
                decoration: InputDecoration(
                  labelText: languageService.text('settings.autoLockPolicy'),
                  helperText: languageService.text('settings.autoLockHelp'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final seconds in SettingsService.autoLockOptionsSeconds)
                    DropdownMenuItem<int>(
                      value: seconds,
                      child: Text(
                        _autoLockTimeoutLabel(languageService, seconds),
                      ),
                    ),
                ],
                onChanged: (seconds) async {
                  if (seconds == null) return;
                  await save(settingsService.setAutoLockSeconds(seconds));
                },
              ),
              if (onRemoveVault != null) ...[
                const Divider(height: 32),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () {
                    Navigator.of(context).pop();
                    onRemoveVault!();
                  },
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: Text(languageService.text('removal.title')),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(languageService.text('common.ok')),
        ),
      ],
    );
  }

  String _clipboardTimeoutLabel(LanguageService languageService, int seconds) {
    return switch (seconds) {
      0 => languageService.text('settings.clipboardNever'),
      15 => languageService.text('settings.clipboard15Seconds'),
      30 => languageService.text('settings.clipboard30Seconds'),
      60 => languageService.text('settings.clipboard1Minute'),
      300 => languageService.text('settings.clipboard5Minutes'),
      _ => seconds.toString(),
    };
  }

  String _autoLockTimeoutLabel(LanguageService languageService, int seconds) {
    return switch (seconds) {
      0 => languageService.text('settings.autoLockNever'),
      60 => languageService.text('settings.clipboard1Minute'),
      300 => languageService.text('settings.autoLock5Minutes'),
      900 => languageService.text('settings.autoLock15Minutes'),
      1800 => languageService.text('settings.autoLock30Minutes'),
      3600 => languageService.text('settings.autoLock1Hour'),
      _ => seconds.toString(),
    };
  }
}
