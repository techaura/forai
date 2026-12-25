import 'dart:async';

import 'package:cryptography/cryptography.dart'
    show SecretBoxAuthenticationError;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../core/vault/revision_store.dart';
import '../core/vault/vault_repository.dart';
import '../services/bluetooth_keyboard.dart';
import '../services/external_ui_guard.dart';
import '../services/file_service.dart';
import '../services/language_service.dart';
import '../services/settings_service.dart';
import 'language_scope.dart';
import 'master_password_dialog.dart';
import 'restore_password_dialog.dart';
import 'settings_scope.dart';
import 'unlock_page.dart';
import 'vault_removal_dialog.dart';
import 'wallet_page.dart';

/// Application shell.
///
/// Important: the stateful controller lives *below* MaterialApp. Dialogs and
/// snackbars therefore always receive MaterialLocalizations/ScaffoldMessenger.
class WalletWallyApp extends StatelessWidget {
  final GlobalKey<_WalletWallyControllerState> _controllerKey =
      GlobalKey<_WalletWallyControllerState>();

  final LanguageService languageService;
  final SettingsService settingsService;
  final VaultRepository repository;
  final bool reviewRemovalOnly;

  WalletWallyApp({
    super.key,
    required this.languageService,
    required this.settingsService,
    VaultRepository? repository,
    this.reviewRemovalOnly = false,
  }) : repository = repository ?? VaultRepository();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: languageService,
      builder: (context, child) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,

          title: languageService.productName,

          locale: _localeFromTag(languageService.currentLanguage.locale),

          supportedLocales: [
            for (final language in languageService.languages)
              _localeFromTag(language.locale),
          ],

          localizationsDelegates: GlobalMaterialLocalizations.delegates,

          themeMode: ThemeMode.dark,

          darkTheme: ThemeData(
            brightness: Brightness.dark,
            colorSchemeSeed: const Color(0xff4d8dff),
            useMaterial3: true,
          ),

          builder: (context, child) {
            return _UserActivityBoundary(
              onActivity:
                  () => _controllerKey.currentState?._registerUserActivity(),
              child: SettingsScope(
                service: settingsService,
                child: LanguageScope(
                  service: languageService,
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
            );
          },

          home:
              reviewRemovalOnly
                  ? UninstallReviewPage(repository: repository)
                  : _WalletWallyController(
                    key: _controllerKey,
                    repository: repository,
                    settingsService: settingsService,
                  ),
        );
      },
    );
  }

  Locale _localeFromTag(String tag) {
    final parts = tag.replaceAll('_', '-').split('-');

    final languageCode = parts.first;

    String? scriptCode;
    String? countryCode;

    if (parts.length >= 2) {
      if (parts[1].length == 4) {
        scriptCode = parts[1];
      } else {
        countryCode = parts[1];
      }
    }

    if (parts.length >= 3) {
      countryCode = parts[2];
    }

    return Locale.fromSubtags(
      languageCode: languageCode,
      scriptCode: scriptCode,
      countryCode: countryCode,
    );
  }
}

class _UserActivityBoundary extends StatelessWidget {
  final VoidCallback onActivity;
  final Widget child;

  const _UserActivityBoundary({required this.onActivity, required this.child});

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent) onActivity();
        return KeyEventResult.ignored;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => onActivity(),
        onPointerSignal: (_) => onActivity(),
        child: child,
      ),
    );
  }
}

class _WalletWallyController extends StatefulWidget {
  final SettingsService settingsService;
  final VaultRepository repository;

  const _WalletWallyController({
    super.key,
    required this.settingsService,
    required this.repository,
  });

  @override
  State<_WalletWallyController> createState() => _WalletWallyControllerState();
}

class _WalletWallyControllerState extends State<_WalletWallyController> {
  VaultRepository get _repository => widget.repository;

  Timer? _autoLockTimer;
  final _idle = Stopwatch();
  DateTime? _lastActivity;
  static const _sessionChannel = MethodChannel(
    'com.steppefort.walletwally/session',
  );
  late final AppLifecycleListener _appLifecycleListener;
  int _sessionGeneration = 0;

  bool _loading = true;
  bool _busy = false;
  bool _restoring = false;
  bool _hasVault = false;
  String? _error;
  OpenedVault? _opened;

  @override
  void initState() {
    super.initState();
    widget.settingsService.addListener(_handleSettingsChanged);
    ExternalUiGuard.addListener(_handleExternalUiActivityChanged);
    _sessionChannel.setMethodCallHandler((call) async {
      if (call.method == 'lock') await _lock();
    });
    _appLifecycleListener = AppLifecycleListener(
      onStateChange: _handleAppLifecycleState,
    );
    _probe();
  }

  @override
  void didUpdateWidget(covariant _WalletWallyController oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.settingsService, widget.settingsService)) {
      oldWidget.settingsService.removeListener(_handleSettingsChanged);
      widget.settingsService.addListener(_handleSettingsChanged);
      _restartAutoLockTimer();
    }
  }

  @override
  void dispose() {
    _cancelAutoLockTimer();
    _sessionChannel.setMethodCallHandler(null);
    ExternalUiGuard.invalidate();
    widget.settingsService.removeListener(_handleSettingsChanged);
    ExternalUiGuard.removeListener(_handleExternalUiActivityChanged);
    _appLifecycleListener.dispose();
    _opened?.key.destroy();
    super.dispose();
  }

  void _handleSettingsChanged() {
    _autoLockTimer?.cancel();
    _autoLockTimer = null;
    _checkDeadline();
  }

  void _handleExternalUiActivityChanged(bool isActive) {
    if (isActive && _lastActivity == null) {
      // Bound the file picker lifetime even when starting from the login page.
      _restartAutoLockTimer();
    } else if (_checkDeadline() && !isActive && _opened == null) {
      _cancelAutoLockTimer();
    }
  }

  void _handleAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _checkDeadline();
        return;
      case AppLifecycleState.inactive:
        // A pending review or migration must not authorize a restore after
        // the user has left the app with the password already submitted.
        if (_restoring) unawaited(_lock());
        return;
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (ExternalUiGuard.isActive) {
          _checkDeadline();
          return;
        }
        if (_opened != null || _busy) {
          unawaited(_lock());
        }
        return;
      case AppLifecycleState.detached:
        unawaited(_lock());
        return;
    }
  }

  void _registerUserActivity() {
    if (_opened == null || ExternalUiGuard.isActive) return;
    if (_checkDeadline()) _restartAutoLockTimer();
  }

  void _cancelAutoLockTimer() {
    _autoLockTimer?.cancel();
    _autoLockTimer = null;
    _lastActivity = null;
    _idle.stop();
  }

  void _restartAutoLockTimer() {
    _cancelAutoLockTimer();

    if (_opened == null && !ExternalUiGuard.isActive) return;
    _lastActivity = DateTime.now();
    _idle
      ..reset()
      ..start();
    _checkDeadline();
  }

  bool _checkDeadline() {
    final last = _lastActivity;
    if (last == null) return true;
    final seconds = widget.settingsService.autoLockSeconds;
    if (seconds <= 0) return true;
    // Include sleep, and never extend the session on a backward clock change.
    final wall = DateTime.now().difference(last);
    final elapsed = _idle.elapsed;
    final remaining =
        Duration(seconds: seconds) - (wall > elapsed ? wall : elapsed);
    if (wall.isNegative || remaining <= Duration.zero) {
      unawaited(_lock());
      return false;
    }
    _autoLockTimer ??= Timer(remaining, () => unawaited(_lock()));
    return true;
  }

  Future<void> _probe() async {
    try {
      final exists = await _repository.exists();
      if (!mounted) return;
      setState(() {
        _hasVault = exists;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(error);
        _hasVault = true;
        _loading = false;
      });
    }
  }

  Future<void> _run(Future<OpenedVault?> Function() action) async {
    if (_busy) return;
    final operationGeneration = _sessionGeneration;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final opened = await action();
      if (opened == null) return;
      if (!mounted ||
          !_checkDeadline() ||
          operationGeneration != _sessionGeneration) {
        opened.key.destroy();
        if (mounted) await _probe();
        return;
      }

      _sessionGeneration++;
      _opened?.key.destroy();
      setState(() {
        _opened = opened;
        _hasVault = true;
      });
      _restartAutoLockTimer();
    } catch (error) {
      if (!mounted || operationGeneration != _sessionGeneration) return;
      setState(() => _error = _friendlyError(error));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_friendlyError(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendlyError(Object error) {
    final languageService = LanguageScope.of(context);
    final text = error.toString();

    if (error is RevisionStoreException) {
      return languageService.text('vault.historyError');
    }
    if (error is SecretBoxAuthenticationError ||
        error is FormatException ||
        text.contains('Wrong password')) {
      return languageService.text('vault.wrongPasswordOrDamaged');
    }
    if (text.contains('Master password must not be empty')) {
      return languageService.text('vault.masterPasswordEmpty');
    }
    if (text.contains('Local KeyWallet vault does not exist')) {
      return languageService.text('vault.localVaultMissing');
    }
    if (text.contains('Vault is not unlocked')) {
      return languageService.text('vault.notUnlocked');
    }

    return text;
  }

  Future<bool> _confirmVault(
    VaultReview reason,
    int incoming,
    int? previous,
  ) async {
    final language = LanguageScope.of(context);
    final restore =
        reason == VaultReview.rollback || reason == VaultReview.conflict;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder:
              (context) => AlertDialog(
                scrollable: true,
                title: Text(
                  language.text(restore ? 'vault.restore' : 'vault.review'),
                ),
                content: Text(
                  language.text(
                    'vault.${reason.name}',
                    parameters: {
                      'incoming': incoming,
                      'previous': previous,
                      'next': previous == null ? null : previous + 1,
                    },
                  ),
                ),
                actions: [
                  TextButton(
                    autofocus: true,
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(language.text('common.cancel')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(
                      language.text(
                        restore ? 'vault.restore' : 'vault.acceptCopy',
                      ),
                    ),
                  ),
                ],
              ),
        ) ??
        false;
  }

  Future<void> _unlock(String password, {Uint8List? imported}) {
    final generation = _sessionGeneration;
    return _run(
      () => _repository.open(
        password: password,
        imported: imported,
        confirm: (reason, incoming, previous) async {
          if (!mounted || generation != _sessionGeneration) return false;
          final accepted = await _confirmVault(reason, incoming, previous);
          return mounted && generation == _sessionGeneration && accepted;
        },
        requestMigration: () async {
          if (!mounted || generation != _sessionGeneration) return null;
          final change = await showMasterPasswordDialog(
            context,
            migration: true,
          );
          if (!mounted || generation != _sessionGeneration) return null;
          return change?.password;
        },
      ),
    );
  }

  Future<void> _create(String password) {
    return _run(() => _repository.create(password));
  }

  Future<void> _changePassword() async {
    final opened = _opened;
    if (opened == null || _busy) return;
    final change = await showMasterPasswordDialog(context, migration: false);
    if (!mounted || change == null || !identical(opened, _opened)) return;
    await _run(
      () => _repository.changePassword(opened, change.current, change.password),
    );
    if (mounted && _opened != null && !identical(opened, _opened)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            LanguageScope.of(context).text('vault.passwordChanged'),
          ),
        ),
      );
    }
  }

  Future<void> _export() async {
    final languageService = LanguageScope.of(context);
    final opened = _opened;
    if (opened == null) return;
    try {
      final Uint8List raw = await _repository.readRaw(opened: opened);
      if (!mounted || !identical(opened, _opened)) return;
      final saved = await FileService.saveVault(
        raw,
        dialogTitle: languageService.text('fileDialogs.exportVault'),
      );
      if (!mounted || saved == null || !identical(opened, _opened)) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(languageService.text('vault.exported'))),
      );
    } catch (_) {
      if (!mounted || !identical(opened, _opened)) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(languageService.text('details.saveFailed'))),
      );
    }
  }

  Future<void> _restoreVault() async {
    if (_busy || ExternalUiGuard.isActive) return;
    final generation = _sessionGeneration;
    final language = LanguageScope.of(context);
    final picked = await FileService.pickVault(
      dialogTitle: language.text('fileDialogs.importVault'),
    );
    if (picked == null || !mounted || generation != _sessionGeneration) return;
    await _importPickedVault(picked);
  }

  Future<void> _importPickedVault(PickedVaultFile picked) async {
    if (!mounted || _busy) return;
    final generation = _sessionGeneration;
    final password = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => RestorePasswordDialog(fileName: picked.name),
    );
    if (!mounted ||
        generation != _sessionGeneration ||
        password == null ||
        password.isEmpty ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _restoring = true;
    try {
      await _unlock(password, imported: picked.bytes);
    } finally {
      _restoring = false;
    }
  }

  Future<void> _persistOpenedVault() async {
    final opened = _opened;
    if (opened == null) {
      throw StateError('Vault is not unlocked');
    }

    final sessionGeneration = _sessionGeneration;
    final OpenedVault saved;
    try {
      saved = await _repository.save(opened);
    } on RevisionStoreException {
      if (!mounted || !identical(_opened, opened)) return;
      final message = LanguageScope.of(context).text('vault.historyError');
      await _lock();
      if (mounted) setState(() => _error = message);
      return;
    }
    if (!mounted ||
        sessionGeneration != _sessionGeneration ||
        !identical(_opened, opened)) {
      return;
    }

    setState(() => _opened = saved);
    _checkDeadline();
  }

  Future<void> _removeVault() async {
    final opened = _opened;
    if (opened == null || _busy) return;
    final language = LanguageScope.of(context);
    String result = 'removal.failed';
    var started = false;
    try {
      final plan = await _repository.reviewRemoval(opened: opened);
      if (!mounted || !identical(opened, _opened)) return;
      final legacy = await confirmVaultRemoval(context, plan);
      if (!mounted ||
          legacy == null ||
          !identical(opened, _opened) ||
          !_checkDeadline()) {
        return;
      }
      started = true;
      setState(() => _busy = true);
      await _lock();
      await _repository.removeLocalVault(plan, includeLegacy: legacy);
      result = 'removal.done';
    } catch (_) {
      // Partial deletion is possible, including a failed metadata update.
    } finally {
      if (started && mounted) {
        await _probe();
        if (mounted) setState(() => _busy = false);
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(language.text(result))));
  }

  Future<void> _lock() async {
    if (!mounted) return;

    unawaited(BluetoothKeyboard.close());
    ExternalUiGuard.invalidate();
    _cancelAutoLockTimer();
    _sessionGeneration++;

    Navigator.of(
      context,
      rootNavigator: true,
    ).popUntil((route) => route.isFirst);
    if (!mounted) return;

    setState(() {
      _opened?.key.destroy();
      _opened = null;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_opened == null) {
      return UnlockPage(
        key: ValueKey(_sessionGeneration),
        hasVault: _hasVault,
        busy: _busy,
        error: _error,
        onUnlock: _unlock,
        onCreate: _create,
        onImport: _restoreVault,
      );
    }

    return Stack(
      children: [
        WalletPage(
          key: ValueKey(_opened!.stamp.id),
          vaultId: _opened!.stamp.id,
          treePreferences: widget.settingsService.tree,
          vault: _opened!.vault,
          revision: _opened!.revision,
          onChangePassword: _changePassword,
          onRemoveVault: _removeVault,
          onLock: _lock,
          onExportVault: _export,
          onImportVault: _restoreVault,
          onImportPickedVault: _importPickedVault,
          onCheckSession: () async {
            final opened = _opened;
            if (opened == null) throw StateError('Locked');
            await _repository.readRaw(opened: opened);
            if (!identical(_opened, opened)) {
              throw StateError('Session changed');
            }
          },
          onPersist: _persistOpenedVault,
        ),
        if (_busy) ...[
          const ModalBarrier(dismissible: false, color: Colors.black38),
          const Center(child: CircularProgressIndicator()),
        ],
      ],
    );
  }
}
