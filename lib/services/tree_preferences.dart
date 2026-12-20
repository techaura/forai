import 'dart:convert';

import 'package:pointycastle/digests/sha256.dart';

import 'app_preferences.dart';

/// Only opaque group IDs are persisted, scoped to the authenticated vault ID.
/// Imported IDs may contain arbitrary text, so never write them verbatim.
class TreePreferences {
  final AppPreferences _preferences;
  Future<void> _pending = Future.value();

  TreePreferences(this._preferences);

  static String _token(String id) =>
      base64Url.encode(SHA256Digest().process(utf8.encode(id)));

  String _key(String vaultId) => 'expanded_groups_${_token(vaultId)}';

  Future<Set<String>> read(String vaultId, Iterable<String> ids) async {
    await _pending;
    final value = await _preferences.read<String>(_key(vaultId));
    if (value == null) return {};
    final tokens = value.split(',').toSet();
    return {
      for (final id in ids)
        if (id.isNotEmpty && tokens.contains(_token(id))) id,
    };
  }

  Future<void> save(String vaultId, Iterable<String> ids) {
    final value = ids
        .where((id) => id.isNotEmpty)
        .map(_token)
        .toSet()
        .join(',');
    final write = _pending.then(
      (_) => _preferences.write(_key(vaultId), value),
    );
    // Keep later changes writable even if a removable drive was unavailable.
    _pending = write.catchError((Object _) {});
    return write;
  }
}
