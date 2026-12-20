import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:keywallet_multios/core/vault/vault.dart';
import 'package:keywallet_multios/core/vault/vault_node.dart';
import 'package:keywallet_multios/services/language_service.dart';
import 'package:keywallet_multios/ui/language_scope.dart';
import 'package:keywallet_multios/ui/wallet_page.dart';

void main() {
  for (final mobile in [false, true]) {
    testWidgets(
      'select, cancel, drag entry and folder on ${mobile ? "touch" : "desktop"}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize =
            mobile ? const Size(375, 810) : const Size(1280, 780);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final service = LanguageService();
        await tester.runAsync(service.load);
        await service.setLanguage('en');
        final vault = Vault.empty();
        final item = VaultNode(id: '1', type: 'entry', name: 'Mail');
        final work = VaultNode(
          id: '2',
          type: 'group',
          name: 'Work',
          children: [item],
        );
        final home = VaultNode(id: '3', type: 'group', name: 'Personal');
        vault.root.children.addAll([work, home]);
        var saves = 0;
        Future<void> unexpected() async => fail('Unexpected action');
        await tester.pumpWidget(
          LanguageScope(
            service: service,
            child: MaterialApp(
              theme: ThemeData(
                platform:
                    mobile ? TargetPlatform.android : TargetPlatform.windows,
              ),
              home: WalletPage(
                vault: vault,
                revision: 2,
                onLock: unexpected,
                onChangePassword: unexpected,
                onCheckSession: unexpected,
                onExportVault: unexpected,
                onImportVault: unexpected,
                onImportPickedVault: (_) => unexpected(),
                onPersist: () async {
                  saves++;
                },
              ),
            ),
          ),
        );
        expect(find.text('Import module'), findsOneWidget);
        await tester.tap(find.text('Export selection'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(Checkbox), findsNWidgets(4));
        await tester.tap(find.byType(Checkbox).first);
        await tester.pump();
        expect(find.text('Export (3)'), findsOneWidget);
        await tester.tap(find.byType(Checkbox).last);
        await tester.pump();
        expect(find.text('Export (2)'), findsOneWidget);
        await tester.tap(find.text('Export (2)'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Module password'), findsOneWidget);
        await tester.enterText(find.byType(TextFormField).first, 'short');
        await tester.tap(find.widgetWithText(FilledButton, 'Export'));
        await tester.pump();
        expect(find.text('Module password'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(saves, 0);
        expect(find.text('Work'), findsNothing);
        await tester.tap(find.byIcon(Icons.chevron_right).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Work').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Move down'));
        await tester.pumpAndSettle();
        expect(vault.root.children, [home, work]);
        expect(work.children, [item]);
        await tester.tap(find.byTooltip('Move up'));
        await tester.pumpAndSettle();
        expect(vault.root.children, [work, home]);
        expect(saves, 2);
        await tester.tap(find.byIcon(Icons.chevron_right).first);
        await tester.pumpAndSettle();

        Future<void> move(String from, String to) async {
          final start = tester.getCenter(find.text(from).first);
          final end = tester.getCenter(find.text(to).first);
          final gesture = await tester.startGesture(start);
          if (mobile) await tester.pump(const Duration(milliseconds: 600));
          await gesture.moveBy(const Offset(24, 0));
          await tester.pump();
          await gesture.moveTo(end);
          await tester.pump();
          await gesture.up();
          await tester.pumpAndSettle();
        }

        await move('Mail', 'Personal');
        expect(home.children, [item]);
        expect(work.children, isEmpty);
        await move('Personal', 'Work');
        expect(work.children, [home]);
        expect(home.children, [item]);
        expect(saves, 4);
      },
    );
  }
}
