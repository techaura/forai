import 'package:flutter/material.dart';

import '../core/vault/vault_module.dart';
import '../core/vault/vault_node.dart';
import '../services/tree_preferences.dart';
import 'language_scope.dart';

String nodeDisplayName(VaultNode node) {
  if (node.isGroup && node.id == 'root' && node.name == 'WalletWalley') {
    return 'WalletWally';
  }
  return node.name;
}

class VaultTree extends StatefulWidget {
  final VaultNode root;
  final String? vaultId;
  final TreePreferences? preferences;
  final VaultNode? selected;
  final ModuleSelection? selection;
  final ValueChanged<VaultNode> onSelected;
  final void Function(VaultNode, VaultNode)? onMove;

  const VaultTree({
    super.key,
    required this.root,
    this.vaultId,
    this.preferences,
    this.selected,
    this.selection,
    required this.onSelected,
    this.onMove,
  });

  @override
  State<VaultTree> createState() => _VaultTreeState();
}

class _VaultTreeState extends State<VaultTree> {
  final _expanded = <VaultNode, bool>{};
  EdgeDraggingAutoScroller? _scroller;
  int _changes = 0;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final preferences = widget.preferences;
    final id = widget.vaultId;
    final generation = ++_changes;
    if (preferences == null || id == null) return;
    final groups = subtree(widget.root).where((node) => node.isGroup).toList();
    try {
      final open = await preferences.read(id, groups.map((node) => node.id));
      if (!mounted || generation != _changes) return;
      setState(() {
        for (final node in groups) {
          if (open.contains(node.id)) _expanded[node] = true;
        }
      });
    } catch (_) {
      _settingsError();
    }
  }

  void _settingsError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(LanguageScope.of(context).text('settings.saveFailed')),
      ),
    );
  }

  Future<void> _save() async {
    _changes++;
    final id = widget.vaultId;
    if (id == null) return;
    try {
      await widget.preferences?.save(
        id,
        _expanded.entries
            .where((entry) => entry.value)
            .map((entry) => entry.key.id),
      );
    } catch (_) {
      _settingsError();
    }
  }

  void _toggle(VaultNode node, bool open) {
    setState(() => _expanded[node] = open);
    _save();
  }

  @override
  void didUpdateWidget(VaultTree oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.root != oldWidget.root || widget.vaultId != oldWidget.vaultId) {
      _expanded.clear();
      _restore();
      return;
    }
    final before = _expanded.length;
    if (_expanded.isNotEmpty) {
      final live = subtree(widget.root).toSet();
      _expanded.removeWhere((node, _) => !live.contains(node));
    }
    var changed = before != _expanded.length;
    if (widget.selected != null && widget.selected != oldWidget.selected) {
      bool reveal(VaultNode current) {
        if (current == widget.selected) return true;
        if (!current.children.any(reveal)) return false;
        if (_expanded[current] != true) {
          _expanded[current] = true;
          changed = true;
        }
        return true;
      }

      reveal(widget.root);
    }
    if (changed) _save();
  }

  @override
  void dispose() {
    _scroller?.stopAutoScroll();
    super.dispose();
  }

  void _scroll(DragUpdateDetails details) {
    if (!mounted) return;
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable == null) return;
    _scroller ??= EdgeDraggingAutoScroller(scrollable, velocityScalar: 12);
    _scroller!.startAutoScrollIfNecessary(
      Rect.fromCenter(center: details.globalPosition, width: 1, height: 72),
    );
  }

  Widget _draggable(VaultNode node, Widget child) {
    final feedback = Material(
      elevation: 5,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Text(node.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.android || platform == TargetPlatform.iOS) {
      return LongPressDraggable<VaultNode>(
        data: node,
        feedback: feedback,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragUpdate: _scroll,
        onDragEnd: (_) => _scroller?.stopAutoScroll(),
        child: child,
      );
    }
    return Draggable<VaultNode>(
      data: node,
      feedback: feedback,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragUpdate: _scroll,
      onDragEnd: (_) => _scroller?.stopAutoScroll(),
      child: child,
    );
  }

  Widget _row(VaultNode node, int depth, bool open) {
    final language = LanguageScope.of(context);
    final selection = widget.selection;
    final colors = Theme.of(context).colorScheme;
    final name = nodeDisplayName(node);
    final kind =
        node.kind.isEmpty ? '' : language.text('details.kinds.${node.kind}');
    final selected = widget.selected == node;
    final movable = widget.onMove != null && node != widget.root;
    final row = InkWell(
      onTap: () => widget.onSelected(node),
      child: Padding(
        padding: EdgeInsets.only(
          left: (depth * 14.0).clamp(0, selection == null ? 84 : 56),
          right: 6,
        ),
        child: Row(
          children: [
            if (node.isGroup && node.children.isNotEmpty)
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _toggle(node, !open),
                icon: Icon(open ? Icons.expand_more : Icons.chevron_right),
              )
            else
              const SizedBox(width: 36, height: 44),
            if (selection != null)
              Checkbox(
                tristate: true,
                value: selection.state(node),
                onChanged: (_) => widget.onSelected(node),
              ),
            Icon(
              node.isGroup
                  ? (open ? Icons.folder_open : Icons.folder_outlined)
                  : Icons.key,
              size: 19,
              color: selected ? colors.primary : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (node.isEntry && node.kind.isNotEmpty)
                      Text(
                        kind == '[details.kinds.${node.kind}]'
                            ? node.kind
                            : kind,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
            if (movable)
              Tooltip(
                message: language.text('transfer.move'),
                child: const Icon(Icons.drag_indicator, size: 18),
              ),
          ],
        ),
      ),
    );
    final child = movable ? _draggable(node, row) : row;
    Widget surface(bool hovering) => Material(
      color:
          hovering
              ? colors.primaryContainer
              : selected
              ? colors.secondaryContainer
              : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: child,
    );
    if (!node.isGroup || widget.onMove == null) return surface(false);
    return DragTarget<VaultNode>(
      onWillAcceptWithDetails:
          (details) => canMoveNode(widget.root, details.data, node),
      onAcceptWithDetails: (details) {
        _toggle(node, true);
        widget.onMove!(details.data, node);
      },
      builder: (_, candidates, _) => surface(candidates.isNotEmpty),
    );
  }

  Iterable<Widget> _rows(VaultNode node, int depth) sync* {
    // Export has an independent, temporary selection tree.
    final expanded = _expanded[node] ?? (widget.selection != null && depth < 2);
    yield KeyedSubtree(
      key: ObjectKey(node),
      child: _row(node, depth, expanded),
    );
    if (expanded) {
      for (final child in node.children) {
        yield* _rows(child, depth + 1);
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      Column(children: _rows(widget.root, 0).toList());
}
