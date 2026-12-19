// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:keywallet_multios/services/language_service.dart';
import 'package:keywallet_multios/services/settings_service.dart';
import 'package:keywallet_multios/ui/app.dart';
import 'package:keywallet_multios/ui/language_scope.dart';
import 'package:keywallet_multios/ui/master_password_dialog.dart';
import 'package:keywallet_multios/ui/unlock_page.dart';

void main() {
  testWidgets(
    'creation requires confirmation while legacy import accepts a short password',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final service = LanguageService();
      await tester.runAsync(service.load);
      await service.setLanguage('en');
      String? created;
      String? imported;
      await tester.pumpWidget(
        LanguageScope(
          service: service,
          child: MaterialApp(
            home: UnlockPage(
              hasVault: false,
              busy: false,
              error: null,
              onCreate: (value) async {
                created = value;
              },
              onUnlock: (_) async => fail('Unexpected unlock'),
              onImport: (value) async {
                imported = value;
              },
            ),
          ),
        ),
      );
      final fields = find.byType(TextField);
      await tester.enterText(fields.first, 'old');
      await tester.tap(find.text('Create'));
      await tester.pump();
      expect(created, isNull);
      await tester.tap(find.text('Import .kwvault'));
      expect(imported, 'old');
      const phrase = 'forest lake snow river';
      await tester.enterText(fields.first, phrase);
      await tester.tap(find.text('Create'));
      await tester.pump();
      expect(created, isNull);
      expect(find.text('Passwords do not match.'), findsOneWidget);
      await tester.enterText(fields.last, phrase);
      await tester.tap(find.text('Create'));
      expect(created, phrase);
    },
  );

  testWidgets(
    'migration explains compatibility and returns a confirmed password',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final service = LanguageService();
      await tester.runAsync(service.load);
      await service.setLanguage('en');
      await tester.pumpWidget(
        LanguageScope(
          service: service,
          child: const MaterialApp(home: Scaffold()),
        ),
      );
      final result = showMasterPasswordDialog(
        tester.element(find.byType(Scaffold)),
        migration: true,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('KWV1'), findsOneWidget);
      const phrase = 'night sky morning birds';
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, phrase);
      await tester.enterText(fields.last, phrase);
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect((await result)?.password, phrase);
    },
  );

  test('WalletWalleyApp can be constructed', () {
    final app = WalletWalleyApp(
      languageService: LanguageService(),
      settingsService: SettingsService(),
    );

    expect(app, isNotNull);
  });
}
