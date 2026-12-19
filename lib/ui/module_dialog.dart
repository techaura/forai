import 'package:flutter/material.dart';

import '../core/crypto/kwv2_crypto.dart';
import '../core/vault/vault_module.dart';
import '../core/vault/vault_node.dart';
import 'language_scope.dart';
import 'vault_tree.dart';

Future<ModuleSelection?> selectModuleItems(
  BuildContext context,
  VaultNode root,
) {
  final selection = ModuleSelection(root);
  final language = LanguageScope.of(context);
  return showDialog<ModuleSelection>(
    context: context,
    builder:
        (context) => StatefulBuilder(
          builder:
              (context, update) => AlertDialog(
                insetPadding: const EdgeInsets.all(16),
                title: Text(language.text('transfer.export')),
                content: SizedBox(
                  width: 520,
                  child: SingleChildScrollView(
                    child: VaultTree(
                      root: root,
                      selection: selection,
                      onSelected:
                          (node) => update(() => selection.toggle(node)),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(language.text('common.cancel')),
                  ),
                  FilledButton(
                    onPressed:
                        selection.count == 0
                            ? null
                            : () => Navigator.pop(context, selection),
                    child: Text(
                      '${language.text('common.export')} (${selection.count})',
                    ),
                  ),
                ],
              ),
        ),
  );
}

Future<String?> modulePassword(BuildContext context, {String? fileName}) {
  final export = fileName == null;
  final language = LanguageScope.of(context);
  final form = GlobalKey<FormState>();
  var password = '';
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder:
        (context) => AlertDialog(
          scrollable: true,
          title: Text(
            language.text(export ? 'transfer.export' : 'transfer.import'),
          ),
          content: SizedBox(
            width: 420,
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (fileName != null)
                    Text(
                      fileName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  Text(
                    language.text(
                      export ? 'transfer.newPassword' : 'transfer.destination',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    autofocus: true,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: language.text('transfer.password'),
                      helperText:
                          export ? language.text('vault.passwordRule') : null,
                      helperMaxLines: 4,
                      errorMaxLines: 4,
                    ),
                    onChanged: (value) => password = value,
                    validator: (_) {
                      if (export && !MasterPassword.accepts(password)) {
                        return language.text('vault.passwordRule');
                      }
                      return password.isEmpty
                          ? language.text('transfer.password')
                          : null;
                    },
                  ),
                  if (export) ...[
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
                  Navigator.pop(context, password);
                }
              },
              child: Text(
                language.text(export ? 'common.export' : 'common.import'),
              ),
            ),
          ],
        ),
  );
}
