import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/vault/vault.dart';
import 'package:keywallet_multios/core/vault/vault_module.dart';
import 'package:keywallet_multios/core/vault/vault_node.dart';
import 'package:keywallet_multios/services/app_preferences.dart';
import 'package:keywallet_multios/services/language_service.dart';
import 'package:keywallet_multios/services/tree_preferences.dart';
import 'package:keywallet_multios/ui/language_scope.dart';
import 'package:keywallet_multios/ui/vault_tree.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'portable state writes only opaque IDs, serializes rapid changes and isolates wallets',
    () async {
      final folder = await Directory.systemTemp.createTemp('tree-state-');
      addTearDown(() => folder.delete(recursive: true));
      await File('${folder.path}/portable.flag').create();
      Future<TreePreferences> open() async => TreePreferences(
        await AppPreferences.forWindowsExecutable(
          File('${folder.path}/WalletWally.exe'),
        ),
      );
      final store = await open();
      const ids = ['private label', 'second label', 'root'];
      expect(await store.read('wallet A', ids), isEmpty);
      await Future.wait([
        store.save('wallet A', ids),
        store.save('wallet A', []),
        store.save('wallet A', ['private label', 'root']),
      ]);
      final data =
          await File('${folder.path}/userdata/settings.json').readAsString();
      for (final name in ['private label', 'second label', 'wallet A']) {
        expect(data, isNot(contains(name)));
      }
      final reopened = await open();
      expect(await reopened.read('wallet A', ids), {'private label', 'root'});
      expect(await reopened.read('wallet B', ids), isEmpty);
      expect(await reopened.read('wallet A', ['root']), {'root'});
    },
  );

  test(
    'reordering moves one sibling, retains identity and rolls back a failed write',
    () async {
      final root = Vault.empty().root;
      final a = VaultNode(id: '1', name: 'same', type: 'entry');
      final b = VaultNode(id: '2', name: 'same', type: 'group');
      root.children.addAll([a, b]);
      var saves = 0;
      Future<void> persist() async {
        saves++;
      }

      await reorderNode(root, a, -1, persist);
      await reorderNode(root, b, 1, persist);
      await reorderNode(root, root, 1, persist);
      expect(saves, 0);
      await reorderNode(root, b, -1, persist);
      expect(saves, 1);
      expect(root.children, [b, a]);
      await expectLater(
        reorderNode(root, a, -1, () async => throw StateError('disk')),
        throwsStateError,
      );
      expect(root.children, [b, a]);
      final saved = VaultNode.fromJson(root.toJson());
      expect(saved.children.map((n) => n.id), ['2', '1']);
    },
  );

  testWidgets(
    'collapsed by default, restores nested state after restart and rename',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final language = LanguageService();
      await tester.runAsync(language.load);
      final root = Vault.empty().root;
      root.children.add(
        VaultNode(
          id: 'section',
          name: 'Section',
          type: 'group',
          children: [VaultNode(id: 'item', name: 'Mail', type: 'entry')],
        ),
      );
      Future<void> restart(String id) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          LanguageScope(
            service: language,
            child: MaterialApp(
              home: Scaffold(
                body: VaultTree(
                  root: VaultNode.fromJson(root.toJson()),
                  preferences: TreePreferences(AppPreferences()),
                  vaultId: id,
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await restart('first');
      expect(find.text('Section'), findsNothing);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byIcon(Icons.chevron_right).first);
        await tester.pumpAndSettle();
      }
      expect(find.text('Mail'), findsOneWidget);
      root.children.first.name = 'Renamed';
      await restart('second');
      expect(find.text('Mail'), findsNothing);
      await restart('first');
      expect(find.text('Renamed'), findsOneWidget);
      expect(find.text('Mail'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.expand_more).first);
      await tester.pumpAndSettle();
      await restart('first');
      expect(find.text('Renamed'), findsNothing);
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text('Mail'), findsOneWidget);
    },
  );
}
