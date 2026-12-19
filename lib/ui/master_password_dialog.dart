import 'package:flutter/material.dart';

import '../core/crypto/kwv2_crypto.dart';
import 'language_scope.dart';

typedef PasswordChange = ({String current, String password});

Future<PasswordChange?> showMasterPasswordDialog(
  BuildContext context, {
  required bool migration,
}) {
  final language = LanguageScope.of(context);
  final form = GlobalKey<FormState>();
  var current = '';
  var password = '';

  return showDialog<PasswordChange>(
    context: context,
    barrierDismissible: false,
    builder:
        (context) => AlertDialog(
          scrollable: true,
          title: Text(
            language.text(migration ? 'vault.upgrade' : 'vault.changePassword'),
          ),
          content: SizedBox(
            width: 440,
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (migration)
                    Text(language.text('vault.upgradeNotice'))
                  else
                    TextFormField(
                      autofocus: true,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: language.text('vault.currentPassword'),
                      ),
                      onChanged: (value) => current = value,
                    ),
                  const SizedBox(height: 16),
                  TextFormField(
                    autofocus: migration,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: language.text('vault.newPassword'),
                      helperText: language.text('vault.passwordRule'),
                      helperMaxLines: 4,
                      errorMaxLines: 4,
                    ),
                    onChanged: (value) => password = value,
                    validator:
                        (value) =>
                            MasterPassword.accepts(value ?? '')
                                ? null
                                : language.text('vault.passwordRule'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: language.text('vault.confirmPassword'),
                    ),
                    validator:
                        (value) =>
                            value == password
                                ? null
                                : language.text('vault.passwordMismatch'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(language.text('common.cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) {
                  Navigator.pop(context, (
                    current: current,
                    password: password,
                  ));
                }
              },
              child: Text(
                language.text(migration ? 'vault.upgrade' : 'common.save'),
              ),
            ),
          ],
        ),
  );
}
