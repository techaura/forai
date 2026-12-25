import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/vault/password_entry.dart';
import '../services/bluetooth_keyboard.dart';
import '../services/clipboard_service.dart';
import '../services/system_paste.dart';
import 'bluetooth_keyboard_dialog.dart';
import 'language_scope.dart';

class PasswordEditor extends StatefulWidget {
  final PasswordEntry? initial;
  const PasswordEditor({super.key, this.initial});

  @override
  State<PasswordEditor> createState() => _PasswordEditorState();
}

class _PasswordEditorState extends State<PasswordEditor> {
  final _form = GlobalKey<FormState>();
  final _lengthField = GlobalKey<FormFieldState<String>>();
  late String _name = widget.initial?.name ?? '';
  late String _login = widget.initial?.login ?? '';
  late final _password = TextEditingController(text: widget.initial?.password);
  late final _additional = TextEditingController(
    text: widget.initial?.additional,
  );
  late bool _showAdditional = _additional.text.isEmpty;
  var _length = PasswordGenerator.defaultLength;
  bool _symbols = true;
  bool _visible = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onInactive: () {
        if (!mounted) return;
        setState(() {
          _visible = false;
          _showAdditional = _additional.text.isEmpty;
        });
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _password.dispose();
    _additional.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LanguageScope.of(context).text;
    final additionalDecoration = InputDecoration(
      labelText: t('credentials.additional'),
      suffixIcon: IconButton(
        tooltip: t(
          _showAdditional
              ? 'credentials.hideAdditional'
              : 'credentials.showAdditional',
        ),
        onPressed: () => setState(() => _showAdditional = !_showAdditional),
        icon: Icon(_showAdditional ? Icons.visibility_off : Icons.visibility),
      ),
    );
    return AlertDialog(
      scrollable: true,
      title: Text(t('credentials.password')),
      content: SizedBox(
        width: 430,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                initialValue: _name,
                autofocus: true,
                decoration: InputDecoration(labelText: t('common.name')),
                onChanged: (value) => _name = value,
                validator:
                    (_) =>
                        _name.trim().isEmpty ? t('credentials.required') : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: _login,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: t('credentials.optional'),
                ),
                onChanged: (value) => _login = value,
                validator:
                    (_) =>
                        PasswordEntry.isSingleLine(_login)
                            ? null
                            : t('credentials.invalid'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                obscureText: !_visible,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: t('credentials.password'),
                  suffixIcon: IconButton(
                    tooltip: t(
                      _visible ? 'credentials.hide' : 'credentials.show',
                    ),
                    onPressed: () => setState(() => _visible = !_visible),
                    icon: Icon(
                      _visible ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return t('credentials.required');
                  }
                  return PasswordEntry.isSingleLine(value)
                      ? null
                      : t('credentials.invalid');
                },
              ),
              const SizedBox(height: 12),
              if (_showAdditional)
                TextFormField(
                  controller: _additional,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  minLines: 2,
                  maxLines: 5,
                  keyboardType: TextInputType.multiline,
                  decoration: additionalDecoration,
                )
              else
                InputDecorator(
                  decoration: additionalDecoration,
                  child: Text(_additional.text.isEmpty ? '' : '••••••••••••'),
                ),
              const Divider(height: 30),
              TextFormField(
                key: _lengthField,
                initialValue: _length.toString(),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: t('credentials.length')),
                onChanged: (value) => _length = int.tryParse(value) ?? 0,
                validator:
                    (_) =>
                        _length >= PasswordGenerator.minLength &&
                                _length <= PasswordGenerator.maxLength
                            ? null
                            : t('credentials.range'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _symbols,
                title: Text(t('credentials.symbols')),
                onChanged: (value) => setState(() => _symbols = value!),
              ),
              FilledButton.tonalIcon(
                onPressed: () {
                  if (!_lengthField.currentState!.validate()) return;
                  _password.text = PasswordGenerator.generate(
                    _length,
                    symbols: _symbols,
                  );
                  setState(() => _visible = false);
                },
                icon: const Icon(Icons.refresh),
                label: Text(t('common.generate')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('common.cancel')),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(
              context,
              PasswordEntry(
                name: _name.trim(),
                login: _login,
                password: _password.text,
                additional: _additional.text,
              ),
            );
          },
          child: Text(t('common.save')),
        ),
      ],
    );
  }
}

class _PasteDialog extends StatefulWidget {
  final PasteAction action;
  final String target;

  const _PasteDialog({required this.action, required this.target});

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  bool _unavailable = false;

  @override
  void initState() {
    super.initState();
    _wait();
  }

  Future<void> _wait() async {
    try {
      final triggered = await SystemPaste.waitForHotkey();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.pop(context, triggered);
    } on PlatformException {
      if (mounted) setState(() => _unavailable = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LanguageScope.of(context).text;
    return AlertDialog(
      scrollable: true,
      title: Text(t('credentials.${widget.action.name}Paste')),
      content: SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t(_unavailable ? 'credentials.noHotkey' : 'credentials.hotkey'),
            ),
            if (widget.target.isNotEmpty) ...[
              const Divider(height: 28),
              Text(t('credentials.check')),
              const SizedBox(height: 12),
              Text(
                widget.target,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, false),
          child: Text(t('common.cancel')),
        ),
        if (widget.target.isNotEmpty)
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('credentials.paste')),
          ),
      ],
    );
  }
}

class PasswordDetails extends StatefulWidget {
  final PasswordEntry entry;
  final VoidCallback? onEdit;
  const PasswordDetails({super.key, required this.entry, this.onEdit});

  @override
  State<PasswordDetails> createState() => _PasswordDetailsState();
}

class _PasswordDetailsState extends State<PasswordDetails> {
  String? _revealed;
  bool _sending = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onInactive: () {
        if (mounted && _revealed != null) setState(() => _revealed = null);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _paste(PasteAction action) async {
    if (_sending) return;
    final t = LanguageScope.of(context).text;
    final entry = widget.entry;
    setState(() {
      _sending = true;
      _revealed = null;
    });
    try {
      await SystemPaste.run(
        action: action,
        entry: entry,
        stillSelected:
            () =>
                mounted &&
                widget.entry.login == entry.login &&
                widget.entry.password == entry.password &&
                widget.onEdit != null,
        confirm:
            (target) async =>
                await showDialog<bool>(
                  context: context,
                  builder: (_) => _PasteDialog(action: action, target: target),
                ) ??
                false,
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      final key =
          error.code == 'field' ? 'credentials.field' : 'credentials.stopped';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(t(key))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LanguageScope.of(context).text;
    final entry = widget.entry;
    final busy = _sending || widget.onEdit == null;
    Widget field(String value, PasteAction? action) {
      final key = action?.name ?? 'additional';
      final secret = action != PasteAction.login;
      final visible = _revealed == key;
      final label = t('credentials.$key');
      return Card.outlined(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              Text(
                secret && !visible ? '••••••••••••' : value,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 16),
              ),
              const SizedBox(height: 8),
              Wrap(
                children: [
                  if (secret)
                    IconButton(
                      tooltip:
                          action == null
                              ? t(
                                visible
                                    ? 'credentials.hideAdditional'
                                    : 'credentials.showAdditional',
                              )
                              : t(
                                visible
                                    ? 'credentials.hide'
                                    : 'credentials.show',
                              ),
                      onPressed:
                          busy
                              ? null
                              : () => setState(
                                () => _revealed = visible ? null : key,
                              ),
                      icon: Icon(
                        visible ? Icons.visibility_off : Icons.visibility,
                      ),
                    ),
                  TextButton.icon(
                    onPressed:
                        busy
                            ? null
                            : () async {
                              final copied = await ClipboardService.copyText(
                                value,
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    t(
                                      copied
                                          ? 'details.artifactCopied'
                                          : 'details.copyFailed',
                                      parameters: {'artifactName': label},
                                    ),
                                  ),
                                ),
                              );
                            },
                    icon: const Icon(Icons.copy, size: 18),
                    label: Text(t('common.copy')),
                  ),
                  if (BluetoothKeyboard.supported)
                    TextButton.icon(
                      onPressed:
                          busy
                              ? null
                              : () async {
                                setState(() {
                                  _sending = true;
                                  _revealed = null;
                                });
                                try {
                                  await showDialog<void>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder:
                                        (_) => BluetoothKeyboardDialog(
                                          label: label,
                                          value: value,
                                        ),
                                  );
                                } finally {
                                  if (mounted) setState(() => _sending = false);
                                }
                              },
                      icon: const Icon(Icons.keyboard, size: 18),
                      label: Text(t('keyboard.type')),
                    ),
                  if (action != null && SystemPaste.supported)
                    TextButton.icon(
                      onPressed: busy ? null : () => _paste(action),
                      icon: const Icon(Icons.content_paste, size: 18),
                      label: Text(t('credentials.${action.name}Paste')),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (entry.login.isNotEmpty) field(entry.login, PasteAction.login),
        field(entry.password, PasteAction.password),
        if (entry.additional.isNotEmpty) field(entry.additional, null),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (SystemPaste.supported && entry.login.isNotEmpty)
              FilledButton.icon(
                onPressed: busy ? null : () => _paste(PasteAction.pair),
                icon: const Icon(Icons.input),
                label: Text(t('credentials.pairPaste')),
              ),
            OutlinedButton.icon(
              onPressed: busy ? null : widget.onEdit,
              icon: const Icon(Icons.edit),
              label: Text(t('credentials.edit')),
            ),
          ],
        ),
        if (SystemPaste.supported) ...[
          const SizedBox(height: 12),
          Text(
            t('credentials.help'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}
