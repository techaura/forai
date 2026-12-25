import 'package:flutter/material.dart';

import 'language_scope.dart';

class RestorePasswordDialog extends StatefulWidget {
  final String fileName;

  const RestorePasswordDialog({super.key, required this.fileName});

  @override
  State<RestorePasswordDialog> createState() => _RestorePasswordDialogState();
}

class _RestorePasswordDialogState extends State<RestorePasswordDialog> {
  final _password = TextEditingController();
  late final AppLifecycleListener _lifecycle;
  bool _obscure = true;
  Key _fieldKey = UniqueKey();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _reset();
      },
    );
  }

  void _reset() {
    _password.clear();
    setState(() {
      _obscure = true;
      // Discard the editor's undo history along with the visible text.
      _fieldKey = UniqueKey();
    });
  }

  void _submit() {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true ||
        _password.text.isEmpty) {
      return;
    }
    final value = _password.text;
    _reset();
    Navigator.pop(context, value);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LanguageScope.of(context).text;
    return AlertDialog(
      scrollable: true,
      title: Text(
        t('vault.importTitle', parameters: {'fileName': widget.fileName}),
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t('vault.importReplaceWarning')),
            const SizedBox(height: 16),
            TextField(
              key: _fieldKey,
              controller: _password,
              autofocus: true,
              obscureText: _obscure,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: t('vault.importPassword'),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure ? Icons.visibility : Icons.visibility_off,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            _reset();
            Navigator.pop(context);
          },
          child: Text(t('common.cancel')),
        ),
        FilledButton(onPressed: _submit, child: Text(t('common.import'))),
      ],
    );
  }
}
