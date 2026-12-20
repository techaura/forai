import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../crypto/kwv2_crypto.dart';
import '../formats/kwv2.dart';
import 'vault.dart';
import 'vault_node.dart';

Iterable<VaultNode> subtree(VaultNode node) sync* {
  yield node;
  for (final child in node.children) {
    yield* subtree(child);
  }
}

/// Explicit selection is by object identity, including in old vaults with
/// missing or duplicate IDs. A partially selected group contributes only its
/// name and the path to the selected descendants.
class ModuleSelection {
  final VaultNode root;
  final _selected = <VaultNode>{};

  late final _parents = {
    for (final parent in subtree(root))
      for (final child in parent.children) child: parent,
  };

  ModuleSelection(this.root);

  int get count => _selected.length;

  bool? state(VaultNode node) {
    if (node != root && _selected.contains(node)) return true;
    final descendants = subtree(node).skip(1);
    if (!descendants.any(_selected.contains)) return false;
    if (node == root && descendants.every(_selected.contains)) return true;
    return null;
  }

  void toggle(VaultNode node) {
    if (state(node) == true) {
      _selected.removeAll(subtree(node));
      for (
        var parent = _parents[node];
        parent != null;
        parent = _parents[parent]
      ) {
        _selected.remove(parent);
      }
    } else {
      _selected.addAll(subtree(node));
      _selected.remove(root);
    }
  }

  VaultNode? _project(VaultNode node) {
    if (_selected.contains(node)) return node;
    final children =
        node.children.map(_project).whereType<VaultNode>().toList();
    if (children.isEmpty) return null;
    return VaultNode(
      id: '',
      name: node.name,
      type: 'group',
      children: children,
    );
  }

  Future<Uint8List> encrypt(String password) async {
    final payload = Vault.empty();
    payload.root.children.addAll(
      root.children.map(_project).whereType<VaultNode>(),
    );
    if (payload.root.children.isEmpty) throw StateError('Empty selection');
    final key = await Kwv2Key.create(password);
    try {
      return await key.encrypt(payload, 1, purpose: ContainerPurpose.module);
    } finally {
      key.destroy();
    }
  }
}

class VaultModule {
  final List<VaultNode> _items;

  VaultModule._(this._items);

  static Future<VaultModule> decrypt(Uint8List bytes, String password) async {
    final container = Kwv2Container.parse(
      bytes,
      purpose: ContainerPurpose.module,
    );
    final key = await Kwv2Key.unlock(container, password);
    try {
      final payload = await key.decrypt(container);
      if (payload.version != 1 ||
          payload.root.children.isEmpty ||
          subtree(
            payload.root,
          ).any((n) => !n.isGroup && (!n.isEntry || n.children.isNotEmpty))) {
        throw const FormatException('Invalid transfer tree');
      }
      return VaultModule._(payload.root.children);
    } finally {
      key.destroy();
    }
  }

  /// Never reuse an ID supplied by another vault. Build the additions before
  /// touching the live tree, and commit all of them in one revision.
  Future<VaultNode> insert(
    VaultNode root,
    Future<void> Function() persist,
  ) async {
    final ids = subtree(root).map((node) => node.id).toSet();
    final random = Random.secure();
    String nextId() {
      while (true) {
        final id = base64Url.encode(
          List.generate(16, (_) => random.nextInt(256)),
        );
        if (ids.add(id)) return id;
      }
    }

    VaultNode copy(VaultNode node) => VaultNode(
      id: nextId(),
      name: node.name,
      type: node.type,
      kind: node.kind,
      meta: node.meta,
      extra: node.extra,
      files: node.files,
      children: node.children.map(copy).toList(),
    );

    final existing =
        root.children.where((n) => n.isGroup && n.name == 'Import').firstOrNull;
    final folder =
        existing ?? VaultNode(id: nextId(), name: 'Import', type: 'group');
    final names = folder.children.map((n) => n.name).toSet();
    final additions = _items.map(copy).toList();
    for (final item in additions) {
      final base = item.name;
      var index = 2;
      while (!names.add(item.name)) {
        item.name = '$base (${index++})';
      }
    }
    if (existing == null) root.children.add(folder);
    folder.children.addAll(additions);
    try {
      await persist();
      return folder;
    } catch (_) {
      folder.children.removeRange(
        folder.children.length - additions.length,
        folder.children.length,
      );
      if (existing == null) root.children.remove(folder);
      rethrow;
    }
  }
}

/// Reorder siblings without changing the parent, IDs or descendants.
Future<void> reorderNode(
  VaultNode parent,
  VaultNode node,
  int direction,
  Future<void> Function() persist,
) async {
  final siblings = parent.children;
  final index = siblings.indexOf(node);
  final next = index + direction;
  if (!parent.isGroup ||
      direction.abs() != 1 ||
      index < 0 ||
      next < 0 ||
      next >= siblings.length) {
    return;
  }
  siblings.insert(next, siblings.removeAt(index));
  try {
    await persist();
  } catch (_) {
    siblings.insert(index, siblings.removeAt(next));
    rethrow;
  }
}

bool canMoveNode(VaultNode root, VaultNode node, VaultNode destination) =>
    node != root &&
    destination.isGroup &&
    !destination.children.contains(node) &&
    !subtree(node).contains(destination);

Future<void> moveNode(
  VaultNode root,
  VaultNode node,
  VaultNode destination,
  Future<void> Function() persist,
) async {
  if (!canMoveNode(root, node, destination) ||
      !subtree(root).contains(destination)) {
    throw ArgumentError('Invalid destination');
  }
  final parent = subtree(root).firstWhere((p) => p.children.contains(node));
  final index = parent.children.indexOf(node);
  parent.children.removeAt(index);
  destination.children.add(node);
  try {
    await persist();
  } catch (_) {
    destination.children.remove(node);
    parent.children.insert(index, node);
    rethrow;
  }
}
