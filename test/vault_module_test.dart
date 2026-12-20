import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart'
    show SecretBoxAuthenticationError;
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/crypto/kwv2_crypto.dart';
import 'package:keywallet_multios/core/formats/kwv2.dart';
import 'package:keywallet_multios/core/vault/vault.dart';
import 'package:keywallet_multios/core/vault/vault_module.dart';
import 'package:keywallet_multios/core/vault/vault_node.dart';
import 'package:keywallet_multios/core/vault/vault_repository.dart';
import 'test_revision_store.dart';

const password = 'silver river moss 47';
VaultNode group(String name, [List<VaultNode>? children]) =>
    VaultNode(id: name, type: 'group', name: name, children: children);
VaultNode entry(String name) => VaultNode(
  id: name,
  type: 'entry',
  name: name,
  kind: 'password',
  files: [
    VaultArtifact(name: 'data', data: Uint8List.fromList([0, 128, 255])),
  ],
  meta: {'purpose': 'example'},
  extra: {'future': 42},
);

void main() {
  test(
    'module size includes header, encrypted length and tag, even at exact multiples',
    () async {
      final key = await Kwv2Key.create(password);
      addTearDown(key.destroy);
      final vault = Vault.empty();
      vault.root.name = '';
      final base = vault.toUtf8Bytes().length;
      const overhead = 68 + 4 + 16;
      for (final size in [16383, 16384, 16385, 32768, 32769]) {
        vault.root.name = 'a' * (size - overhead - base);
        final encrypted = await key.encrypt(
          vault,
          1,
          purpose: ContainerPurpose.module,
        );
        expect(encrypted.length, (size / 16384).ceil() * 16384);
        final parsed = Kwv2Container.parse(
          encrypted,
          purpose: ContainerPurpose.module,
        );
        expect((await key.decrypt(parsed)).root.name, vault.root.name);
      }
      final standard = await key.encrypt(vault, 1);
      expect(standard.length, vault.toUtf8Bytes().length + 68 + 16);
      expect(
        () => Kwv2Container.parse(standard, purpose: ContainerPurpose.module),
        throwsFormatException,
      );
    },
  );

  test(
    'selection keeps only the requested path and authenticates padding',
    () async {
      final item = entry('selected');
      final folder = group('inner', [item, entry('excluded')])
        ..meta['secret'] = 'excluded';
      final root = group('root', [
        group('parent', [folder]),
        entry('unrelated'),
      ]);
      final choice = ModuleSelection(root);
      await expectLater(choice.encrypt(password), throwsStateError);
      choice.toggle(item);
      expect(choice.state(folder), isNull);
      expect(choice.count, 1);
      await expectLater(choice.encrypt('short'), throwsArgumentError);
      final bytes = await choice.encrypt(password);
      expect(bytes.length, 16384);
      expect(String.fromCharCodes(bytes.take(4)), 'KWM1');
      expect(() => Kwv2Container.parse(bytes), throwsFormatException);
      expect(
        () => Kwv2Container.parse(
          bytes.sublist(0, bytes.length - 1),
          purpose: ContainerPurpose.module,
        ),
        throwsFormatException,
      );
      final module = await VaultModule.decrypt(bytes, password);
      final target = group('root');
      await expectLater(
        module.insert(target, () async => throw StateError('disk')),
        throwsStateError,
      );
      expect(target.children, isEmpty);
      final imported = await module.insert(target, () async {});
      expect(subtree(imported).map((n) => n.name), [
        'Import',
        'parent',
        'inner',
        'selected',
      ]);
      expect(subtree(imported).elementAt(2).meta, isEmpty);
      final copy = subtree(imported).last;
      expect(copy.id, isNot(item.id));
      expect(copy.meta, item.meta);
      expect(copy.extra, item.extra);
      expect(copy.files.single.data, item.files.single.data);
      await expectLater(
        VaultModule.decrypt(bytes, 'other strong password'),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      bytes[bytes.length - 17] ^= 1;
      await expectLater(
        VaultModule.decrypt(bytes, password),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    },
  );

  test(
    'whole folders transfer once between wallets and preserve destination credentials',
    () async {
      final dir = await Directory.systemTemp.createTemp('module-test-');
      addTearDown(() => dir.delete(recursive: true));
      final src = VaultRepository(
        directory: await Directory('${dir.path}/from').create(),
        store: TestRevisionStore(),
      );
      final dst = VaultRepository(
        directory: await Directory('${dir.path}/to').create(),
        store: TestRevisionStore(),
      );
      final a = await src.create('source wallet password');
      addTearDown(a.key.destroy);
      final leaf = entry('ssh');
      final empty = group('empty');
      final folder = group('work', [leaf, empty]);
      a.vault.root.children.addAll([folder, entry('note')]);
      final source = await src.save(a);
      final original = await src.readRaw(opened: source);
      final selection = ModuleSelection(a.vault.root)..toggle(a.vault.root);
      expect(selection.count, 4);
      selection.toggle(leaf);
      expect(selection.state(folder), isNull);
      expect(selection.state(a.vault.root), isNull);
      selection.toggle(folder);
      expect(selection.state(a.vault.root), isTrue);
      final module = await VaultModule.decrypt(
        await selection.encrypt(password),
        password,
      );
      const localPassword = 'separate wallet password';
      var b = await dst.create(localPassword);
      final id = b.stamp.id;
      final root = b.vault.root;
      final local = entry('local');
      root.children.add(local);
      b = await dst.save(b);
      final before = b.revision;
      Future<void> persist() async {
        b = await dst.save(b);
      }

      final first = await module.insert(root, persist);
      expect(b.revision, before + 1);
      expect(first.children.map((n) => n.name), ['work', 'note']);
      expect(first.children.first.children.last.children, isEmpty);
      await module.insert(root, persist);
      expect(first.children.map((n) => n.name), [
        'work',
        'note',
        'work (2)',
        'note (2)',
      ]);
      expect(
        subtree(root).map((n) => n.id).toSet().length,
        subtree(root).length,
      );
      await moveNode(root, first.children.first, root, persist);
      expect(b.stamp.id, id);
      expect(b.revision, before + 3);
      b.key.destroy();
      final reopened =
          (await dst.open(
            password: localPassword,
            confirm: unexpectedReview,
            requestMigration: () async => null,
          ))!;
      addTearDown(reopened.key.destroy);
      expect(reopened.vault.root.children.map((n) => n.name), [
        'local',
        'Import',
        'work',
      ]);
      expect(reopened.vault.root.children.last.children.map((n) => n.name), [
        'ssh',
        'empty',
      ]);
      expect(await src.readRaw(opened: source), original);
    },
  );

  test(
    'moves reject cycles, invalid targets and roll back a failed save in place',
    () async {
      final leaf = entry('key');
      final nested = group('sub');
      final parent = group('group', [leaf, nested]);
      final root = group('root', [parent]);
      final before = jsonEncode(root.toJson());
      for (final (source, target) in [
        (root, parent),
        (parent, nested),
        (parent, parent),
        (nested, leaf),
        (leaf, parent),
        (leaf, group('outside')),
      ]) {
        await expectLater(
          moveNode(root, source, target, () async => fail('unexpected write')),
          throwsArgumentError,
        );
      }
      await expectLater(
        moveNode(root, leaf, nested, () async => throw StateError('disk full')),
        throwsStateError,
      );
      expect(jsonEncode(root.toJson()), before);
      await moveNode(root, leaf, nested, () async {});
      expect(nested.children.single, same(leaf));
      expect(parent.children, [nested]);
    },
  );
}
