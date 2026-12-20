import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'vault_node.dart';

class PasswordGenerator {
  static const minLength = 12;
  static const maxLength = 256;
  static const defaultLength = 20;
  static final _random = Random.secure();

  static String generate(int length, {bool symbols = true}) {
    RangeError.checkValueInInterval(length, minLength, maxLength, 'length');
    final groups = [
      'abcdefghijklmnopqrstuvwxyz',
      'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
      '0123456789',
      if (symbols) r'!@#$%&*+-_=?.',
    ];
    final alphabet = groups.join();
    // Reject candidates missing a requested character class.
    while (true) {
      final result = List.generate(
        length,
        (_) => alphabet[_random.nextInt(alphabet.length)],
      );
      if (groups.every((group) => result.any(group.contains))) {
        return result.join();
      }
    }
  }
}

class PasswordEntry {
  static const kind = 'password';
  static const _login = 'login.txt';
  static const _password = 'password.txt';
  // Kept inside the encrypted node. Older clients preserve unknown fields
  // without showing the recovery text as a generic attachment or metadata.
  static const _additional = 'walletwally.additional';

  final String name;
  final String login;
  final String password;
  final String additional;

  const PasswordEntry({
    required this.name,
    required this.login,
    required this.password,
    this.additional = '',
  });

  static bool isSingleLine(String value) =>
      !value.contains(RegExp(r'[\x00-\x1f\x7f]'));

  static PasswordEntry? read(VaultNode node) {
    if (!node.isEntry || node.kind != kind) return null;
    final passwords = node.files.where((f) => f.name == _password);
    final logins = node.files.where((f) => f.name == _login);
    if (passwords.length != 1 || logins.length > 1) return null;
    try {
      final password = utf8.decode(passwords.single.data);
      final login = logins.isEmpty ? '' : utf8.decode(logins.single.data);
      if (password.isEmpty || !isSingleLine(login) || !isSingleLine(password)) {
        return null;
      }
      final additional = node.extra[_additional] ?? '';
      if (additional is! String) return null;
      return PasswordEntry(
        name: node.name,
        login: login,
        password: password,
        additional: additional,
      );
    } on FormatException {
      return null;
    }
  }

  VaultNode toNode(String id, {VaultNode? previous}) {
    VaultArtifact field(String name, String value) => VaultArtifact(
      name: name,
      contentType: 'text/plain',
      data: Uint8List.fromList(utf8.encode(value)),
    );
    final extra = <String, dynamic>{...?previous?.extra}..remove(_additional);
    if (additional.isNotEmpty) extra[_additional] = additional;
    return VaultNode(
      id: id,
      type: 'entry',
      kind: kind,
      name: name,
      meta: previous?.meta,
      extra: extra,
      files: [
        if (login.isNotEmpty) field(_login, login),
        field(_password, password),
        if (previous != null) ...otherFiles(previous),
      ],
    );
  }

  static Iterable<VaultArtifact> otherFiles(VaultNode node) =>
      node.files.where((f) => f.name != _password && f.name != _login);
}
