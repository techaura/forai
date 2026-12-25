import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/vault/revision_store.dart';
import 'package:keywallet_multios/core/vault/vault_repository.dart';
import 'package:keywallet_multios/services/language_service.dart';
import 'package:keywallet_multios/ui/language_scope.dart';
import 'package:keywallet_multios/ui/vault_removal_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory current;
  late Directory legacy;
  late File target;
  late File old;
  late DeviceRevisionStore store;
  late VaultRepository repo;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ww-removal-test-');
    addTearDown(() => root.delete(recursive: true));
    current = await Directory('${root.path}/WalletWally').create();
    legacy = await Directory('${root.path}/ProductName').create();
    target = File('${current.path}/vault.kwvault');
    old = File('${legacy.path}/vault.kwvault');
    store = DeviceRevisionStore(portableDirectory: current);
    repo = VaultRepository(
      directory: current,
      legacyDirectory: legacy,
      store: store,
    );
  });

  test(
    'SEC-14 removes only confirmed vault and recovery files, clears active history',
    () async {
      final opened = await repo.create('synthetic test vault only');
      addTearDown(opened.key.destroy);
      await store.write(opened.stamp, history: true);
      final backup = File('${target.path}.bak');
      final pending = File('${target.path}.tmp');
      final external = File('${current.path}/export.kwvault');
      await backup.writeAsBytes(List.filled(70000, 13));
      await pending.writeAsString('unfinished');
      await external.writeAsString('keep');
      await old.writeAsString('old');
      final plan = await repo.reviewRemoval(opened: opened);
      expect(plan.paths.length, 3);
      expect(plan.hasLegacy, isTrue);
      await repo.removeLocalVault(plan, includeLegacy: false);
      for (final file in [target, pending, backup]) {
        expect(await file.exists(), isFalse);
      }
      expect(await store.read(), isNull);
      expect(await store.read(opened.stamp.id), isNull);
      expect(await external.readAsString(), 'keep');
      expect(await old.readAsString(), 'old');
      final next = await repo.reviewRemoval();
      await expectLater(
        repo.removeLocalVault(next, includeLegacy: false),
        throwsStateError,
      );
      await repo.removeLocalVault(next, includeLegacy: true);
      expect(await repo.exists(), isFalse);
    },
    skip: !Platform.isWindows,
  );

  test(
    'SEC-14 changed contents and new recovery files invalidate consent',
    () async {
      await target.writeAsString('before');
      final plan = await repo.reviewRemoval();
      await target.writeAsString('after!');
      await expectLater(
        repo.removeLocalVault(plan, includeLegacy: false),
        throwsStateError,
      );
      expect(await target.readAsString(), 'after!');
      final next = await repo.reviewRemoval();
      await File('${target.path}.bak').writeAsString('new');
      await expectLater(
        repo.removeLocalVault(next, includeLegacy: false),
        throwsStateError,
      );
      expect(await target.readAsString(), 'after!');
    },
  );

  test('SEC-14 never overwrites hard linked files', () async {
    final unrelated = File('${root.path}/unrelated.txt');
    await unrelated.writeAsString('keep');
    final link = await Process.run('fsutil.exe', [
      'hardlink',
      'create',
      target.path,
      unrelated.path,
    ]);
    expect(link.exitCode, 0);
    final plan = await repo.reviewRemoval();
    await expectLater(
      repo.removeLocalVault(plan, includeLegacy: false),
      throwsA(isA<FileSystemException>()),
    );
    expect(await unrelated.readAsString(), 'keep');
  }, skip: !Platform.isWindows);

  testWidgets(
    'SEC-14 cancel, scope change and focus loss cannot confirm removal',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final language = LanguageService();
      await tester.runAsync(language.load);
      await language.setLanguage('en');
      final plan =
          (await tester.runAsync(() async {
            await target.writeAsString('keep');
            await old.writeAsString('older');
            return repo.reviewRemoval();
          }))!;
      await tester.pumpWidget(
        LanguageScope(
          service: language,
          child: const MaterialApp(home: Scaffold()),
        ),
      );
      final screen = tester.element(find.byType(Scaffold));
      final first = confirmVaultRemoval(screen, plan);
      await tester.pumpAndSettle();
      expect(find.text(plan.paths.single), findsOneWidget);
      expect(find.text(plan.legacyPaths.single), findsOneWidget);
      final button = find.byType(FilledButton);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await first, isNull);
      final second = confirmVaultRemoval(screen, plan);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'DELETE');
      await tester.pump();
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      final scope = find.byType(CheckboxListTile);
      await tester.ensureVisible(scope);
      await tester.pumpAndSettle();
      await tester.tap(scope);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(await second, isNull);
    },
  );
}
