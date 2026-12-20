import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/bluetooth_keyboard.dart';
import 'language_scope.dart';

class KeyboardSetupButton extends StatelessWidget {
  final bool enabled;
  const KeyboardSetupButton({super.key, required this.enabled});

  @override
  Widget build(BuildContext context) {
    if (!BluetoothKeyboard.supported) return const SizedBox.shrink();
    return IconButton(
      tooltip: BluetoothKeyboard.serviceName,
      icon: const Icon(Icons.bluetooth),
      onPressed:
          !enabled
              ? null
              : () {
                FocusScope.of(context).unfocus();
                showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => const BluetoothKeyboardDialog.setup(),
                );
              },
    );
  }
}

class BluetoothKeyboardDialog extends StatefulWidget {
  final String? label;
  final String? value;

  const BluetoothKeyboardDialog.setup({super.key}) : label = null, value = null;

  const BluetoothKeyboardDialog({
    super.key,
    required this.label,
    required this.value,
  });

  @override
  State<BluetoothKeyboardDialog> createState() =>
      _BluetoothKeyboardDialogState();
}

class _BluetoothKeyboardDialogState extends State<BluetoothKeyboardDialog> {
  List<KeyboardHost> _hosts = const [];
  KeyboardHost? _host;
  String? _error;
  bool _busy = false;
  bool _finished = false;
  bool _rename = false;
  String? _phone;
  int? _duration;

  @override
  void initState() {
    super.initState();
    if (widget.value == null || BluetoothKeyboard.canType(widget.value!)) {
      unawaited(_run(_load));
    } else {
      _error = 'invalid';
    }
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  void _cancel() {
    if (_finished) return;
    _finished = true;
    unawaited(BluetoothKeyboard.close());
  }

  Future<void> _load() async {
    final devices = await BluetoothKeyboard.devices();
    if (!mounted || _finished) return;
    _hosts = devices;
    _host = devices.where((d) => d.connected).firstOrNull;
    if (_host == null && (widget.value == null || _phone != null)) {
      _phone = await BluetoothKeyboard.prepare();
    }
  }

  Future<void> _pair() async {
    _phone = await BluetoothKeyboard.prepare();
    if (!mounted || _finished) return;
    _duration = await BluetoothKeyboard.discover(rename: _rename);
    if (!mounted || _finished) return;
    _rename = false;
    // Some OEMs stop the foreground Activity during system consent.
    // Check the registration again before telling the user to pair.
    await _load();
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy || _finished) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
    } on PlatformException catch (error) {
      if (!mounted || _finished) return;
      const reasons = {
        'permission',
        'unsupported',
        'disabled',
        'failed',
        'timeout',
        'registration',
        'refused',
        'otherHost',
        'visibility',
        'renameFailed',
        'invalid',
        'caps',
        'numLock',
        'stopped',
      };
      _error = reasons.contains(error.code) ? error.code : 'stopped';
      if (_error != 'caps' && _error != 'numLock') {
        _phone = null;
        _duration = null;
        _host = null;
        _hosts = const [];
        await BluetoothKeyboard.close();
      }
    } on MissingPluginException {
      _error = 'unsupported';
    } finally {
      if (mounted && !_finished) setState(() => _busy = false);
    }
  }

  Future<void> _type(KeyboardHost host, {required bool test}) async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    await BluetoothKeyboard.send(
      host.id,
      test ? BluetoothKeyboard.sample : widget.value!,
    );
    if (!mounted || test || ModalRoute.of(context)?.isCurrent != true) return;
    _finished = true;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = LanguageScope.of(context).text;
    final host = _host;
    final canPair =
        !_busy &&
        host == null &&
        !const {
          'permission',
          'disabled',
          'invalid',
          'unsupported',
          'registration',
        }.contains(_error);
    return PopScope<void>(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _cancel();
      },
      child: AlertDialog(
        scrollable: true,
        title: Text(BluetoothKeyboard.serviceName),
        content: SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Text(
                  t('keyboard.$_error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (host != null) ...[
                Text(
                  host.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(host.id, textDirection: TextDirection.ltr),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Windows · Alt + NumPad'),
                  value: BluetoothKeyboard.windowsCodes,
                  onChanged:
                      _busy
                          ? null
                          : (value) => setState(() {
                            BluetoothKeyboard.windowsCodes = value;
                            _error = null;
                          }),
                ),
                Text(
                  t(
                    BluetoothKeyboard.windowsCodes
                        ? 'keyboard.windows'
                        : 'keyboard.check',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed:
                      _busy ? null : () => _run(() => _type(host, test: true)),
                  child: Text(
                    '${t('keyboard.test')}  ${BluetoothKeyboard.sample}',
                  ),
                ),
                if (widget.value != null)
                  FilledButton.icon(
                    onPressed:
                        _busy
                            ? null
                            : () => _run(() => _type(host, test: false)),
                    icon: const Icon(Icons.keyboard),
                    label: Text('${t('keyboard.type')} · ${widget.label}'),
                  ),
              ] else if (canPair) ...[
                if (_phone != null) ...[
                  Text(
                    t('keyboard.ready'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(_phone!, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
                if (_duration != null)
                  Text(
                    t('keyboard.pairHelp', parameters: {'seconds': _duration}),
                  )
                else
                  Text(t('keyboard.choose')),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _rename,
                  onChanged:
                      (value) => setState(() => _rename = value ?? false),
                  title: Text(t('keyboard.rename')),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.bluetooth_searching),
                  onPressed: () => _run(_pair),
                  label: Text(t('keyboard.pair')),
                ),
                if (_hosts.isNotEmpty) Text(t('keyboard.paired')),
                for (final device in _hosts)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      device.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(device.id, textDirection: TextDirection.ltr),
                    trailing: const Icon(Icons.bluetooth),
                    onTap:
                        () => _run(() async {
                          await BluetoothKeyboard.connect(device.id);
                          if (mounted) _host = device;
                        }),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          if (!_busy && host != null && widget.value == null)
            FilledButton(
              onPressed: () {
                _finished = true;
                Navigator.pop(context);
              },
              child: Text(t('keyboard.done')),
            ),
          if (!_busy &&
              host == null &&
              _error != 'invalid' &&
              _error != 'unsupported')
            TextButton(
              onPressed: () => _run(_load),
              child: Text(t('keyboard.refresh')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              t(host != null ? 'keyboard.disconnect' : 'common.cancel'),
            ),
          ),
        ],
      ),
    );
  }
}
