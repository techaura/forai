import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/vault/password_entry.dart';
import 'package:keywallet_multios/core/vault/vault.dart';
import 'package:keywallet_multios/core/vault/vault_module.dart';
import 'package:keywallet_multios/core/vault/vault_node.dart';
import 'package:keywallet_multios/services/language_service.dart';
import 'package:keywallet_multios/services/system_paste.dart';
import 'package:keywallet_multios/ui/language_scope.dart';
import 'package:keywallet_multios/ui/password_entry.dart';
import 'package:shared_preferences/shared_preferences.dart';

const credential = PasswordEntry(
  name: 'Example',
  login: 'test@example.invalid',
  password: ' тест 9!pass ',
  additional: '  Test  data\nДругий рядок  ',
);

void main() {
  test(
    'password generation counts characters, enforces minimum and classes',
    () {
      for (final length in [12, 13, 20, 64, 256]) {
        for (final symbols in [true, false]) {
          final value = PasswordGenerator.generate(length, symbols: symbols);
          expect(value, hasLength(length));
          expect(value, matches('[a-z]'));
          expect(value, matches('[A-Z]'));
          expect(value, matches('[0-9]'));
          expect(value.contains(RegExp('[^a-zA-Z0-9]')), symbols);
        }
      }
      expect(() => PasswordGenerator.generate(11), throwsRangeError);
      expect(() => PasswordGenerator.generate(257), throwsRangeError);
    },
  );

  test(
    'login and password survive encrypted transfer and edits without trimming',
    () async {
      final node = credential.toNode('id');
      final root = Vault.empty().root..children.add(node);
      final selection = ModuleSelection(root)..toggle(node);
      const transferPassword = 'unrelated package password';
      final module = await VaultModule.decrypt(
        await selection.encrypt(transferPassword),
        transferPassword,
      );
      final folder = await module.insert(Vault.empty().root, () async {});
      final item = folder.children.single;
      final copy = PasswordEntry.read(item)!;
      expect(copy.login, credential.login);
      expect(copy.password, credential.password);
      expect(copy.additional, credential.additional);
      expect(PasswordEntry.otherFiles(item), isEmpty);
      item.extra['unrelated'] = 123;
      item.files.add(VaultArtifact(name: 'note', data: Uint8List(0)));
      final edited = const PasswordEntry(
        name: 'renamed',
        login: '',
        password: 'old',
      ).toNode(item.id, previous: item);
      expect(PasswordEntry.read(edited)!.login, isEmpty);
      expect(PasswordEntry.read(edited)!.additional, isEmpty);
      expect(edited.extra, {'unrelated': 123});
      expect(PasswordEntry.read(item)!.additional, credential.additional);
      expect(PasswordEntry.otherFiles(edited).single.name, 'note');
      expect(PasswordEntry.isSingleLine('a\nb'), isFalse);
      expect(PasswordEntry.isSingleLine('a\u0000b'), isFalse);
    },
  );

  testWidgets(
    'password editor generates exactly 12 characters and details hide them',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final language = LanguageService();
      await tester.runAsync(language.load);
      await language.setLanguage('en');
      await tester.pumpWidget(
        LanguageScope(
          service: language,
          child: const MaterialApp(home: Scaffold()),
        ),
      );
      final result = showDialog<PasswordEntry>(
        context: tester.element(find.byType(Scaffold)),
        builder: (_) => const PasswordEditor(),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Site');
      await tester.enterText(fields.at(1), 'testuser');
      await tester.enterText(fields.at(3), credential.additional);
      await tester.enterText(fields.last, '11');
      await tester.ensureVisible(find.text('Generate'));
      await tester.tap(find.text('Generate'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a length from 12 to 256.'), findsOneWidget);
      await tester.enterText(fields.last, '12');
      await tester.ensureVisible(find.text('Generate'));
      await tester.tap(find.text('Generate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final entry = (await result)!;
      expect(entry.password.length, 12);
      expect(entry.login, 'testuser');
      expect(entry.additional, credential.additional);
      await tester.pumpWidget(
        LanguageScope(
          service: language,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PasswordDetails(entry: entry, onEdit: () {}),
              ),
            ),
          ),
        ),
      );
      expect(find.text(entry.password), findsNothing);
      expect(find.text('Additional'), findsOneWidget);
      expect(find.text(credential.additional), findsNothing);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String? clipboard;
      const android = MethodChannel(
        'com.steppefort.keywallet_multios/clipboard',
      );
      messenger.setMockMethodCallHandler(android, (call) async {
        if (call.method == 'setSensitiveText') {
          clipboard = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(android, null));
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final copy = find.text('Copy').last;
      await tester.ensureVisible(copy);
      await tester.pumpAndSettle();
      await tester.tap(copy);
      await tester.pump();
      expect(clipboard, credential.additional);
      expect(find.text(credential.additional), findsNothing);
      await tester.tap(find.byTooltip('Show additional text'));
      await tester.pump();
      expect(find.text(credential.additional), findsOneWidget);
      expect(find.text(entry.password), findsNothing);
      await tester.ensureVisible(find.byTooltip('Show password'));
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(find.text(entry.password), findsOneWidget);
      expect(find.text(credential.additional), findsNothing);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    'existing additional text starts hidden, can be edited and cleared',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final language = LanguageService();
      await tester.runAsync(language.load);
      await language.setLanguage('ua');
      await tester.pumpWidget(
        LanguageScope(
          service: language,
          child: const MaterialApp(home: Scaffold()),
        ),
      );
      final saved = showDialog<PasswordEntry>(
        context: tester.element(find.byType(Scaffold)),
        builder: (_) => const PasswordEditor(initial: credential),
      );
      await tester.pumpAndSettle();
      expect(find.text('Додатково'), findsOneWidget);
      expect(find.text(credential.additional), findsNothing);
      await tester.tap(find.byTooltip('Показати додатковий текст'));
      await tester.pumpAndSettle();
      final input = find.byType(TextFormField).at(3);
      expect(
        tester.widget<TextFormField>(input).controller!.text,
        credential.additional,
      );
      await tester.enterText(input, '');
      await tester.tap(
        find.widgetWithText(FilledButton, language.text('common.save')),
      );
      await tester.pumpAndSettle();
      final edited = (await saved)!;
      expect(edited.additional, isEmpty);
      expect(edited.password, credential.password);
      expect(edited.login, credential.login);
    },
  );

  group('system paste channel', () {
    const channel = MethodChannel('com.steppefort.walletwally/paste');
    final calls = <MethodCall>[];
    bool selected = true;
    bool rejectField = false;
    String previous = '';
    late Completer<bool> shortcut;
    bool focusReady = true;
    bool lockAfterLogin = false;
    setUp(() {
      calls.clear();
      previous = 'Example site';
      focusReady = true;
      selected = true;
      rejectField = false;
      lockAfterLogin = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'prepare') return previous;
            if (call.method == 'waitForHotkey') return shortcut.future;
            if (call.method == 'ready') return focusReady;
            if (call.method == 'login' && lockAfterLogin) selected = false;
            if (call.method == 'pairPassword' && rejectField) {
              throw PlatformException(code: 'field');
            }
            return null;
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    Future<void> run(PasteAction action, {bool accept = true}) =>
        SystemPaste.run(
          entry: credential,
          action: action,
          stillSelected: () => selected,
          confirm: (title) async => accept && title == 'Example site',
        );
    for (final action in PasteAction.values) {
      testWidgets('only requested fields for ${action.name}, no submit', (
        tester,
      ) async {
        final pending = run(action);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        await pending;
        expect(calls.map((call) => call.method), [
          'prepare',
          'activate',
          'ready',
          'ready',
          if (action != PasteAction.password) 'login',
          if (action == PasteAction.pair) ...['tab', 'pairPassword'],
          if (action == PasteAction.password) 'password',
          'finish',
        ]);
        expect(calls.map((call) => call.arguments).whereType<String>(), [
          if (action != PasteAction.password) credential.login,
          if (action != PasteAction.login) credential.password,
        ]);
      });
    }
    testWidgets(
      'hotkey works without previous window, waits for focus and key release',
      (tester) async {
        previous = '';
        shortcut = Completer<bool>();
        focusReady = false;
        SharedPreferences.setMockInitialValues({});
        final language = LanguageService();
        await tester.runAsync(language.load);
        await language.setLanguage('en');
        await tester.pumpWidget(
          LanguageScope(
            service: language,
            child: MaterialApp(
              home: Scaffold(
                body: PasswordDetails(entry: credential, onEdit: () {}),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Paste login + password'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Ctrl+Shift+F8').hitTestable(),
          findsOneWidget,
        );
        expect(calls.map((c) => c.method), ['prepare', 'waitForHotkey']);
        shortcut.complete(true);
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(calls.map((c) => c.method), contains('ready'));
        expect(calls.where((c) => c.arguments != null), isEmpty);
        focusReady = true;
        for (var i = 0; i < 7; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
        expect(calls.map((c) => c.method).where((m) => m != 'ready'), [
          'prepare',
          'waitForHotkey',
          'activate',
          'login',
          'tab',
          'pairPassword',
          'finish',
        ]);
      },
      skip: !SystemPaste.supported,
    );

    testWidgets('hotkey timeout does not send anything', (tester) async {
      shortcut = Completer<bool>();
      final pending = SystemPaste.run(
        entry: credential,
        action: PasteAction.password,
        stillSelected: () => true,
        confirm: (_) => SystemPaste.waitForHotkey(),
      );
      shortcut.complete(false);
      await pending;
      expect(calls.map((c) => c.method), [
        'prepare',
        'waitForHotkey',
        'finish',
      ]);
    });

    testWidgets('cancellation never activates or sends data', (tester) async {
      await run(PasteAction.pair, accept: false);
      expect(calls.map((c) => c.method), ['prepare', 'finish']);
    });
    testWidgets('locking after login prevents tab and password', (
      tester,
    ) async {
      lockAfterLogin = true;
      final pending = run(PasteAction.pair);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await pending;
      expect(calls.map((c) => c.method), [
        'prepare',
        'activate',
        'ready',
        'ready',
        'login',
        'finish',
      ]);
    });
    testWidgets('failure to verify password field still clears clipboard', (
      tester,
    ) async {
      rejectField = true;
      final pending = expectLater(
        run(PasteAction.pair),
        throwsA(isA<PlatformException>()),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await pending;
      expect(calls.last.method, 'finish');
    });
  });
}
