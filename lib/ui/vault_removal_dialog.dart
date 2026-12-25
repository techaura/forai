import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/vault/vault_removal.dart';
import '../core/vault/vault_repository.dart';
import 'language_scope.dart';

// null cancels, false selects the current directory only, true also selects
// the explicitly listed legacy files. Nothing is selected by a command line.
Future<bool?> confirmVaultRemoval(
  BuildContext context,
  VaultRemovalPlan plan,
) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _RemovalDialog(plan),
);

class _RemovalDialog extends StatefulWidget {
  final VaultRemovalPlan plan;
  const _RemovalDialog(this.plan);
  @override
  State<_RemovalDialog> createState() => _RemovalDialogState();
}

class _RemovalDialogState extends State<_RemovalDialog> {
  final _confirmation = TextEditingController();
  bool _legacy = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed &&
            ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LanguageScope.of(context).text;
    final plan = widget.plan;
    final enabled =
        (_legacy || plan.hasCurrent) && _confirmation.text == 'DELETE';
    return AlertDialog(
      scrollable: true,
      title: Text(t('removal.title')),
      content: SizedBox(
        width: 500,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t('removal.warning')),
            const SizedBox(height: 12),
            for (final path in plan.paths) Text(path),
            if (plan.hasLegacy) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _legacy,
                title: Text(t('removal.legacy')),
                onChanged:
                    (value) => setState(() {
                      _legacy = value == true;
                      _confirmation.clear();
                    }),
              ),
              for (final path in plan.legacyPaths) Text(path),
            ],
            const SizedBox(height: 16),
            Text(t('removal.confirm')),
            TextField(
              controller: _confirmation,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: Text(t('common.cancel')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed:
              enabled
                  ? () {
                    if (_confirmation.text == 'DELETE' &&
                        WidgetsBinding.instance.lifecycleState ==
                            AppLifecycleState.resumed &&
                        ModalRoute.of(context)?.isCurrent == true) {
                      Navigator.pop(context, _legacy);
                    }
                  }
                  : null,
          child: Text(t('removal.action')),
        ),
      ],
    );
  }
}

/// Read-only until the user completes the same confirmation as in Settings.
/// Do not start normal startup recovery or import an older wallet here.
class UninstallReviewPage extends StatefulWidget {
  final VaultRepository repository;
  const UninstallReviewPage({super.key, required this.repository});
  @override
  State<UninstallReviewPage> createState() => _UninstallReviewPageState();
}

class _UninstallReviewPageState extends State<UninstallReviewPage> {
  String? _result;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _review());
  }

  Future<void> _review() async {
    var status = 'removal.empty';
    try {
      final plan = await widget.repository.reviewRemoval();
      if (!mounted) return;
      if (plan.hasCurrent || plan.hasLegacy) {
        final legacy = await confirmVaultRemoval(context, plan);
        if (!mounted) return;
        if (legacy == null) {
          status = 'removal.kept';
        } else {
          await widget.repository.removeLocalVault(plan, includeLegacy: legacy);
          status = 'removal.done';
        }
      }
    } catch (_) {
      status = 'removal.failed';
    }
    if (mounted) setState(() => _result = status);
  }

  @override
  Widget build(BuildContext context) {
    final t = LanguageScope.of(context).text;
    return Scaffold(
      body: Center(
        child:
            _result == null
                ? const CircularProgressIndicator()
                : AlertDialog(
                  title: Text(t('removal.title')),
                  content: Text(t(_result!)),
                  actions: [
                    FilledButton(
                      onPressed: SystemNavigator.pop,
                      child: Text(t('common.ok')),
                    ),
                  ],
                ),
      ),
    );
  }
}
