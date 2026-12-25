import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/crypto/kwv2_crypto.dart';
import 'package:keywallet_multios/core/vault/vault.dart';
import 'package:keywallet_multios/core/vault/vault_node.dart';
import 'package:keywallet_multios/core/vault/vault_repository.dart';
import 'package:keywallet_multios/services/clipboard_service.dart';
import 'package:keywallet_multios/services/external_ui_guard.dart';
import 'package:keywallet_multios/services/file_service.dart';
import 'package:keywallet_multios/services/language_service.dart';
import 'package:keywallet_multios/services/settings_service.dart';
import 'package:keywallet_multios/ui/app.dart';
import 'package:keywallet_multios/ui/unlock_page.dart';
import 'package:keywallet_multios/ui/wallet_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_revision_store.dart';

const _session = MethodChannel('com.steppefort.walletwally/session');
const _paste = MethodChannel('com.steppefort.walletwally/paste');
const _credential = 'synthetic-only-input';
const _marker = 'test-artifact-marker';

class _Key extends Fake implements Kwv2Key {
  bool destroyed = false;
  @override
  void destroy() => destroyed = true;
}

class _Repository extends VaultRepository {
  final key = _Key();
  final vault = Vault.empty();
  final restorePasswords = <String>[];
  Uint8List? restoredBytes;
  bool? reviewAccepted;

  @override
  Future<OpenedVault?> open({
    required String password,
    required Future<String?> Function() requestMigration,
    required ConfirmVault confirm,
    Uint8List? imported,
  }) async {
    restoredBytes = imported;
    restorePasswords.add(password);
    reviewAccepted = await confirm(VaultReview.replacement, 2, 1);
    return null;
  }

  @override
  Future<bool> exists() async => false;
  @override
  Future<OpenedVault> create(String password) async {
    expect(password, _credential);
    return OpenedVault(vault, (
      id: 'fixture',
      revision: 1,
      digest: 'test',
    ), key);
  }

  @override
  Future<Uint8List> readRaw({OpenedVault? opened}) async =>
      Uint8List.fromList([1, 2, 3]);
}

Future<_Repository> _start(WidgetTester tester, {bool open = true}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1520, 960);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final language = LanguageService();
  await tester.runAsync(language.load);
  await language.setLanguage('en');
  final repo = _Repository();
  repo.vault.root.children.addAll([
    for (final name in ['private.pem', 'token.txt', 'git.pub'])
      VaultNode(
        id: name,
        name: name,
        type: 'entry',
        kind: name.endsWith('pub') ? 'github-ssh' : 'file',
        files: [
          VaultArtifact(
            name: name,
            data: Uint8List.fromList(_marker.codeUnits),
          ),
        ],
      ),
  ]);
  await tester.pumpWidget(
    WalletWallyApp(
      languageService: language,
      settingsService: SettingsService(),
      repository: repo,
    ),
  );
  await tester.pumpAndSettle();
  if (open) {
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, _credential);
    await tester.enterText(fields.last, _credential);
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.byType(WalletPage), findsOneWidget);
  }
  return repo;
}

void _mock(
  MethodChannel channel,
  Future<Object?> Function(MethodCall) handler,
) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

void main() {
  testWidgets('Android privacy notice is available before unlock', (
    tester,
  ) async {
    await _start(tester, open: false);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Privacy policy'));
    await tester.pumpAndSettle();
    expect(find.textContaining('steppefort.com@gmail.com'), findsOneWidget);
    expect(find.textContaining('private app cache'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  final platforms = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.windows,
  });

  testWidgets(
    'SEC-13 restore forgets the password on focus loss and cancels pending review',
    (tester) async {
      final repo = await _start(tester);
      final wallet = tester.widget<WalletPage>(find.byType(WalletPage));
      final restore = wallet.onImportPickedVault(
        PickedVaultFile(
          name: 'test.kwvault',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
      );
      await tester.pumpAndSettle();
      final input = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(input, _credential);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byIcon(Icons.visibility));
      await tester.pump();
      final editor = tester.widget<TextField>(input);
      expect(editor.obscureText, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      final reset = tester.widget<TextField>(input);
      expect(reset.key, isNot(editor.key));
      expect(reset.controller!.text, isEmpty);
      expect(reset.obscureText, isTrue);
      if (defaultTargetPlatform == TargetPlatform.windows) {
        await tester.tap(input);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(reset.controller!.text, isEmpty);
      }
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      expect(repo.restorePasswords, isEmpty);
      expect(input, findsOneWidget);

      // Older vaults may use a short password. Only the new input is sent.
      await tester.enterText(input, 'old');
      expect(tester.binding.lifecycleState, AppLifecycleState.resumed);
      expect(ModalRoute.of(tester.element(input))?.isCurrent, isTrue);
      expect(tester.widget<TextField>(input).controller!.text, 'old');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(repo.restorePasswords, ['old']);
      expect(repo.restoredBytes, [1, 2, 3]);
      expect(find.byType(AlertDialog), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await restore;
      expect(repo.reviewAccepted, isFalse);
      expect(repo.key.destroyed, isTrue);
      expect(find.byType(UnlockPage), findsOneWidget);
    },
    variant: platforms,
  );

  testWidgets(
    'SEC-9 Windows replaces a backup, restores it, cleans up on write failure',
    (tester) async {
      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('ww-export-');
        addTearDown(() => dir.delete(recursive: true));
        Future<VaultRepository> repository(String folder) async =>
            VaultRepository(
              directory:
                  await Directory.fromUri(dir.uri.resolve(folder)).create(),
              store: TestRevisionStore(),
            );
        final source = await repository('source');
        final opened = await source.create(_credential);
        addTearDown(opened.key.destroy);
        final raw = await source.readRaw(opened: opened);
        final backup = File.fromUri(dir.uri.resolve('copy.kwvault'));
        await backup.writeAsString('previous');
        var target = backup.path;
        _mock(_session, (call) async {
          expect(call.method, 'chooseExport');
          return target;
        });
        Future<Uri?> save() => FileService.saveVault(raw, dialogTitle: 'Save');
        expect(await save(), backup.uri);
        final copy = await backup.readAsBytes();
        expect(copy, raw);
        final destination = await repository('destination');
        final restored = await destination.open(
          password: _credential,
          imported: copy,
          requestMigration: () async => null,
          confirm: (reason, _, _) async => reason == VaultReview.unverified,
        );
        addTearDown(restored!.key.destroy);
        expect(restored.stamp, opened.stamp);
        target = destination.directory!.path;
        await expectLater(save(), throwsA(isA<FileSystemException>()));
        expect(await backup.readAsBytes(), raw);
        expect(await dir.list().length, 3);
      });
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('SEC-13 background clears both fields and resets concealment', (
    tester,
  ) async {
    await _start(tester, open: false);
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, _credential);
    await tester.enterText(fields.last, _credential);
    await tester.tap(find.byIcon(Icons.visibility));
    await tester.pump();
    expect(tester.widget<TextField>(fields.first).obscureText, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    for (final field in tester.widgetList<TextField>(fields)) {
      expect(field.obscureText, isTrue);
      expect(field.controller!.text, isEmpty);
    }
    await tester.pumpWidget(const SizedBox());
  }, variant: platforms);

  testWidgets('SEC-6 picker cannot renew idle budget, late result discarded', (
    tester,
  ) async {
    final repo = await _start(tester);
    final choice = Completer<String?>();
    await tester.pump(const Duration(seconds: 35));
    final result = ExternalUiGuard.run(() => choice.future);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 15));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(repo.key.destroyed, isFalse);
    await tester.pump(const Duration(seconds: 11));
    expect(repo.key.destroyed, isTrue);
    choice.complete('late');
    expect(await result, isNull);
    await tester.pumpAndSettle();
    expect(find.byType(UnlockPage), findsOneWidget);
  }, variant: platforms);

  testWidgets('SEC-6 Windows lock notification invalidates a pending export', (
    tester,
  ) async {
    final repo = await _start(tester);
    final choice = Completer<String?>();
    _mock(_session, (call) async {
      expect(call.method, 'chooseExport');
      expect(call.arguments.containsKey('bytes'), isFalse);
      return choice.future;
    });
    await tester.tap(find.text('Export vault'));
    await tester.pump();
    expect(ExternalUiGuard.isActive, isTrue);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _session.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('lock')),
      (_) {},
    );
    await tester.pump();
    choice.complete('cancelled');
    await tester.pumpAndSettle();
    expect(repo.key.destroyed, isTrue);
    expect(find.byType(UnlockPage), findsOneWidget);
    expect(find.text('Encrypted vault exported'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'SEC-8 disclosure is explicit, per selection, and cleared on focus loss',
    (tester) async {
      await _start(tester);
      if (find.text('private.pem').evaluate().isEmpty) {
        await tester.tap(find.byIcon(Icons.chevron_right).first);
        await tester.pumpAndSettle();
      }
      for (final name in ['private.pem', 'token.txt', 'git.pub']) {
        await tester.tap(find.text(name).first);
        await tester.pumpAndSettle();
        expect(find.text(_marker), findsNothing);
        expect(find.bySemanticsLabel(RegExp(_marker)), findsNothing);
        await tester.tap(find.text('Show'));
        await tester.pump();
        expect(find.text(_marker), findsOneWidget);
        expect(find.widgetWithText(SelectableText, _marker), findsNothing);
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text(_marker), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
    },
    variant: platforms,
  );

  testWidgets(
    'SEC-8 Android protected copy failure never falls back to plain text',
    (tester) async {
      const channel = MethodChannel(
        'com.steppefort.keywallet_multios/clipboard',
      );
      _mock(channel, (call) async {
        expect(call.method, 'setSensitiveText');
        throw PlatformException(code: 'clipboard_write_failed');
      });
      var plainWrites = 0;
      _mock(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') plainWrites++;
        return null;
      });
      expect(await ClipboardService.copyText(_marker), isFalse);
      expect(plainWrites, 0);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'SEC-8 Windows copy requests protected publication and reports failure',
    (tester) async {
      var writes = 0;
      _mock(_paste, (call) async {
        expect(call.method, 'copy');
        expect(call.arguments, _marker);
        if (++writes == 1) return 42;
        throw PlatformException(code: 'clipboard');
      });
      expect(await ClipboardService.copyText(_marker), isTrue);
      expect(await ClipboardService.copyText(_marker), isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'SEC-9 cancel, provider failure, unverified write and confirmed export',
    (tester) async {
      await _start(tester);
      var attempt = 0;
      var writes = 0;
      _mock(_session, (call) async {
        if (call.method == 'chooseExport') {
          expect(call.arguments.containsKey('bytes'), isFalse);
          return ++attempt == 1 ? null : 'content://test/output';
        }
        expect(call.method, 'writeExport');
        writes++;
        if (attempt == 2) throw PlatformException(code: 'write');
        return attempt == 4;
      });
      for (var i = 1; i <= 4; i++) {
        await tester.tap(find.text('Export vault'));
        await tester.pumpAndSettle();
        expect(writes, i - 1);
        expect(
          find.text('Encrypted vault exported'),
          i == 4 ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Could not save or verify the file.'),
          i == 2 || i == 3 ? findsOneWidget : findsNothing,
        );
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  test(
    'SEC-9 verify full output and fail on truncation, changed or extra data and I/O error',
    () async {
      final expected = Uint8List.fromList([1, 2, 3]);
      await FileService.verifyExport(
        Stream.fromIterable([
          [1],
          [2, 3],
        ]),
        expected,
      );
      for (final bytes in [
        [1, 2],
        [1, 0, 3],
        [1, 2, 3, 4],
      ]) {
        await expectLater(
          FileService.verifyExport(Stream.value(bytes), expected),
          throwsA(isA<FileSystemException>()),
        );
      }
      await expectLater(
        FileService.verifyExport(
          Stream.error(const FileSystemException('media offline')),
          expected,
        ),
        throwsA(isA<FileSystemException>()),
      );
    },
  );
}
