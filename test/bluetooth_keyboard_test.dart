import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/vault/password_entry.dart';
import 'package:keywallet_multios/services/bluetooth_keyboard.dart';
import 'package:keywallet_multios/services/language_service.dart';
import 'package:keywallet_multios/ui/bluetooth_keyboard_dialog.dart';
import 'package:keywallet_multios/ui/language_scope.dart';
import 'package:keywallet_multios/ui/password_entry.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => BluetoothKeyboard.windowsCodes = true);
  test(
    'Windows Alt codes use exactly four keypad digits per printable byte',
    () {
      for (var code = 32; code < 127; code++) {
        final keys = BluetoothKeyboard.encodeWindows(String.fromCharCode(code));
        expect(keys, hasLength(4));
        expect(keys, everyElement(inInclusiveRange(0x59, 0x62)));
        final digits = keys.map((k) => k == 0x62 ? 0 : k - 0x58).join();
        expect(digits, code.toString().padLeft(4, '0'));
      }
      expect(BluetoothKeyboard.encodeWindows('A'), [0x62, 0x62, 0x5e, 0x5d]);
      expect(
        () => BluetoothKeyboard.encodeWindows('A\n'),
        throwsFormatException,
      );
      expect(
        () => BluetoothKeyboard.encodeWindows('AЯ'),
        throwsFormatException,
      );
    },
  );

  test('all printable ASCII symbols use unique US keyboard strokes', () {
    final strokes = <int>{};
    for (var c = 32; c <= 126; c++) {
      final keys = BluetoothKeyboard.encode(String.fromCharCode(c));
      expect(keys, hasLength(2));
      expect(keys.first, anyOf(0, 2));
      expect(
        keys.last,
        anyOf(
          inInclusiveRange(4, 39),
          inInclusiveRange(44, 49),
          inInclusiveRange(51, 56),
        ),
      );
      expect(strokes.add(keys.first * 256 + keys.last), isTrue);
    }
    expect(BluetoothKeyboard.encode('aAZz10 !@#_+?'), [
      0,
      4,
      2,
      4,
      2,
      29,
      0,
      29,
      0,
      30,
      0,
      39,
      0,
      44,
      2,
      30,
      2,
      31,
      2,
      32,
      2,
      45,
      2,
      46,
      2,
      56,
    ]);
    expect(BluetoothKeyboard.encode('[]\\;\'\x60,./'), [
      0,
      47,
      0,
      48,
      0,
      49,
      0,
      51,
      0,
      52,
      0,
      53,
      0,
      54,
      0,
      55,
      0,
      56,
    ]);
    expect(BluetoothKeyboard.encode('A' * 256), hasLength(512));
  });

  test('entire unsupported input is rejected before channel access', () async {
    for (final text in [
      '',
      'a' * 257,
      'ok\t',
      'a\r',
      'a\n',
      'a\x7f',
      'a\x00',
      'тест',
      'A🙂',
    ]) {
      expect(BluetoothKeyboard.canType(text), isFalse);
      await expectLater(
        BluetoothKeyboard.send('host', text),
        throwsFormatException,
      );
    }
  });

  const entry = PasswordEntry(
    name: 'Example',
    login: 'demo',
    password: 'Example!1234',
    additional: 'one\ntwo',
  );
  Future<void> render(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final language = LanguageService();
    await tester.runAsync(language.load);
    await language.setLanguage('en');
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
  }

  testWidgets(
    'Android selects the paired target and sends only on explicit actions',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      final reports = <List<int>>[];
      messenger.setMockMethodCallHandler(BluetoothKeyboard.channel, (
        call,
      ) async {
        calls.add(call.method);
        if (call.method == 'devices') {
          return [
            {'id': 'pc-1', 'name': 'Test PC', 'connected': false},
          ];
        }
        if (call.method == 'connect' || call.method == 'send') {
          expect(call.arguments['id'], 'pc-1');
          if (call.method == 'send') {
            reports.add(List<int>.from(call.arguments['keys'] as Uint8List));
          }
        }
        return null;
      });
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(BluetoothKeyboard.channel, null),
      );
      await render(tester);
      expect(find.text('Type'), findsNWidgets(3));
      expect(calls, isEmpty);
      await tester.tap(find.text('Type').at(1));
      await tester.pumpAndSettle();
      expect(calls, ['devices']);
      await tester.tap(find.text('Test PC'));
      await tester.pumpAndSettle();
      expect(calls, ['devices', 'connect']);
      expect(find.text(entry.password), findsNothing);
      await tester.tap(find.textContaining(BluetoothKeyboard.sample));
      await tester.pumpAndSettle();
      expect(reports, [
        BluetoothKeyboard.encodeWindows(BluetoothKeyboard.sample),
      ]);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(BluetoothKeyboard.windowsCodes, isFalse);
      await tester.ensureVisible(find.text('Type · Password'));
      await tester.tap(find.text('Type · Password'));
      await tester.pumpAndSettle();
      expect(reports.last, BluetoothKeyboard.encode(entry.password));
      expect(calls, ['devices', 'connect', 'send', 'send']);
      final extra = find.text('Type').last;
      await tester.ensureVisible(extra);
      await tester.tap(extra);
      await tester.pumpAndSettle();
      expect(find.textContaining('printable US ASCII'), findsOneWidget);
      expect(reports, hasLength(2));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Bluetooth permission errors do not transmit and back closes the session',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      var denied = true;
      messenger.setMockMethodCallHandler(BluetoothKeyboard.channel, (
        call,
      ) async {
        calls.add(call.method);
        if (call.method == 'devices') {
          if (denied) throw PlatformException(code: 'permission');
          return [
            {'id': 'pc-2', 'name': 'Office', 'connected': true},
          ];
        }
        return null;
      });
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(BluetoothKeyboard.channel, null),
      );
      await render(tester);
      await tester.tap(find.text('Type').first);
      await tester.pumpAndSettle();
      expect(find.text('Allow access to nearby devices.'), findsOneWidget);
      denied = false;
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('Office'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(calls, ['devices', 'close', 'devices', 'close']);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Setup publishes HID before discovery and requires explicit PC selection',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      var paired = false;
      messenger.setMockMethodCallHandler(BluetoothKeyboard.channel, (
        call,
      ) async {
        calls.add(call.method);
        if (call.method == 'prepare') return 'moto g06';
        if (call.method == 'discover') {
          expect(call.arguments['rename'], false);
          paired = true;
          return 120;
        }
        if (call.method == 'devices') {
          return [
            if (paired) {'id': 'pc', 'name': 'Test PC', 'connected': false},
          ];
        }
        return null;
      });
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(BluetoothKeyboard.channel, null),
      );
      SharedPreferences.setMockInitialValues({});
      final language = LanguageService();
      await tester.runAsync(language.load);
      await language.setLanguage('en');
      await tester.pumpWidget(
        LanguageScope(
          service: language,
          child: const MaterialApp(
            home: Scaffold(body: KeyboardSetupButton(enabled: true)),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.bluetooth));
      await tester.pumpAndSettle();
      expect(calls, ['devices', 'prepare']);
      expect(find.text('moto g06'), findsOneWidget);
      await tester.ensureVisible(find.text('Add keyboard in Windows'));
      await tester.tap(find.text('Add keyboard in Windows'));
      await tester.pumpAndSettle();
      expect(calls, [
        'devices',
        'prepare',
        'prepare',
        'discover',
        'devices',
        'prepare',
      ]);
      await tester.ensureVisible(find.text('Test PC'));
      await tester.tap(find.text('Test PC'));
      await tester.pumpAndSettle();
      expect(calls.last, 'connect');
      expect(calls, isNot(contains('send')));
      expect(find.textContaining(BluetoothKeyboard.sample), findsOneWidget);
      expect(find.textContaining('Type ·'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Windows keeps copy and desktop paste without Bluetooth controls',
    (tester) async {
      await render(tester);
      expect(find.text('Type'), findsNothing);
      expect(find.text('Copy'), findsNWidgets(3));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
