import 'package:flutter/material.dart';

import 'language_scope.dart';

class LanguageDropdown extends StatelessWidget {
  final ValueChanged<String> onSelected;

  const LanguageDropdown({super.key, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final languageService = LanguageScope.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(languageService.text('language.label')),
        const SizedBox(width: 8),
        DropdownButton<String>(
          value: languageService.currentLanguageCode,
          isDense: true,
          items: [
            for (final language in languageService.languages)
              DropdownMenuItem<String>(
                value: language.code,
                child: Text(language.name),
              ),
          ],
          onChanged: (code) {
            if (code != null) onSelected(code);
          },
        ),
      ],
    );
  }
}
