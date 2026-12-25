import 'package:flutter/material.dart';

import '../core/crypto/kwv2_crypto.dart';
import 'bluetooth_keyboard_dialog.dart';
import 'settings_dialog.dart';
import 'language_scope.dart';

class UnlockPage extends StatefulWidget {
  final bool hasVault;
  final bool busy;
  final String? error;
  final Future<void> Function(String password) onUnlock;
  final Future<void> Function(String password) onCreate;
  final Future<void> Function() onImport;

  const UnlockPage({
    super.key,
    required this.hasVault,
    required this.busy,
    required this.error,
    required this.onUnlock,
    required this.onCreate,
    required this.onImport,
  });

  @override
  State<UnlockPage> createState() => _UnlockPageState();
}

class _UnlockPageState extends State<UnlockPage> {
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  String? _validationError;
  bool _obscure = true;
  int _inputEpoch = 0;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _clearInput();
      },
    );
  }

  void _clearInput() {
    _password.clear();
    _confirmation.clear();
    setState(() {
      _inputEpoch++;
      _obscure = true;
      _validationError = null;
    });
  }

  Future<void> _submitTo(Future<void> Function(String) action) {
    final value = _password.text;
    _clearInput();
    return action(value);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (widget.busy) return;

    if (widget.hasVault) {
      await _submitTo(widget.onUnlock);
    } else {
      if (!MasterPassword.accepts(_password.text)) {
        setState(() => _validationError = 'vault.passwordRule');
        return;
      }
      if (_password.text != _confirmation.text) {
        setState(() => _validationError = 'vault.passwordMismatch');
        return;
      }
      await _submitTo(widget.onCreate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final languageService = LanguageScope.of(context);

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final centeredHeight =
                constraints.maxHeight > 48 ? constraints.maxHeight - 48 : 0.0;

            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: centeredHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                KeyboardSetupButton(enabled: !widget.busy),
                                IconButton(
                                  tooltip: languageService.text(
                                    'settings.title',
                                  ),
                                  onPressed: () => showSettingsDialog(context),
                                  icon: const Icon(Icons.settings_outlined),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),

                            Text(
                              widget.hasVault
                                  ? languageService.text('unlock.titleUnlock')
                                  : languageService.text('unlock.titleCreate'),
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),

                            const SizedBox(height: 8),

                            Text(
                              widget.hasVault
                                  ? languageService.text(
                                    'unlock.descriptionUnlock',
                                  )
                                  : languageService.text(
                                    'unlock.descriptionCreate',
                                  ),
                            ),

                            const SizedBox(height: 20),

                            TextField(
                              key: ValueKey(('password', _inputEpoch)),
                              controller: _password,
                              enabled: !widget.busy,
                              autocorrect: false,
                              enableSuggestions: false,
                              obscureText: _obscure,
                              autofocus: true,
                              textInputAction:
                                  widget.hasVault
                                      ? TextInputAction.done
                                      : TextInputAction.next,
                              onSubmitted:
                                  widget.hasVault ? (_) => _submit() : null,
                              decoration: InputDecoration(
                                helperText:
                                    widget.hasVault
                                        ? null
                                        : languageService.text(
                                          'vault.passwordRule',
                                        ),
                                helperMaxLines: 5,
                                labelText: languageService.text(
                                  'unlock.masterPassword',
                                ),
                                border: const OutlineInputBorder(),
                                suffixIcon: IconButton(
                                  onPressed: () {
                                    setState(() => _obscure = !_obscure);
                                  },
                                  icon: Icon(
                                    _obscure
                                        ? Icons.visibility
                                        : Icons.visibility_off,
                                  ),
                                ),
                              ),
                            ),

                            if (!widget.hasVault) ...[
                              const SizedBox(height: 12),
                              TextField(
                                key: ValueKey(('confirmation', _inputEpoch)),
                                controller: _confirmation,
                                enabled: !widget.busy,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                onSubmitted: (_) => _submit(),
                                decoration: InputDecoration(
                                  border: const OutlineInputBorder(),
                                  labelText: languageService.text(
                                    'vault.confirmPassword',
                                  ),
                                ),
                              ),
                            ],
                            if (_validationError != null ||
                                widget.error != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _validationError == null
                                    ? widget.error!
                                    : languageService.text(_validationError!),
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ],

                            const SizedBox(height: 20),

                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton(
                                  onPressed: widget.busy ? null : _submit,
                                  child: Text(
                                    widget.hasVault
                                        ? languageService.text('common.open')
                                        : languageService.text('common.create'),
                                  ),
                                ),

                                OutlinedButton.icon(
                                  onPressed:
                                      widget.busy
                                          ? null
                                          : () async {
                                            _clearInput();
                                            await widget.onImport();
                                          },
                                  icon: const Icon(Icons.file_open),
                                  label: Text(
                                    languageService.text('unlock.importVault'),
                                  ),
                                ),
                              ],
                            ),

                            if (widget.busy) ...[
                              const SizedBox(height: 20),
                              const LinearProgressIndicator(),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
