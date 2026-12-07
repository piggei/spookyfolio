import 'package:material_ui/material_ui.dart';

import 'regional_format_scope.dart';
import 'l10n/generated/app_localizations.dart';

class LocalePreferences extends StatelessWidget {
  const LocalePreferences({super.key});
  static const names = {
    'en': 'English',
    'it': 'Italiano',
    'ca': 'Català',
    'de': 'Deutsch',
    'es': 'Español',
    'fr': 'Français',
    'ja': '日本語',
    'ko': '한국어',
    'nl': 'Nederlands',
    'pl': 'Polski',
    'pt': 'Português',
    'tr': 'Türkçe',
    'uk': 'Українська',
    'zh': '中文',
  };
  static const regions = [
    'en-US',
    'en-GB',
    'it-IT',
    'ca-ES',
    'de-DE',
    'es-ES',
    'fr-FR',
    'ja-JP',
    'ko-KR',
    'nl-NL',
    'pl-PL',
    'pt-PT',
    'pt-BR',
    'tr-TR',
    'uk-UA',
    'zh-CN',
    'zh-TW',
  ];
  @override
  Widget build(BuildContext context) {
    final controller = RegionalFormatScope.maybeOf(context);
    if (controller == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final formats = {
      ...regions,
      if (controller.regionalFormat != 'system') controller.regionalFormat,
    };
    return Column(
      children: [
        _PreferenceSelector(
          label: l10n.preferencesLanguage,
          child: DropdownButton<String>(
            isExpanded: true,

            value: controller.language,
            items: [
              DropdownMenuItem(
                value: 'system',
                child: Text(l10n.preferencesSystemDefault),
              ),
              for (final entry in names.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (value) async {
              if (value != null) {
                try {
                  await controller.setLanguage(value);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Builder(
                          builder: (snackContext) => Text(
                            AppLocalizations.of(snackContext)!
                                .preferencesSaveFailed,
                          ),
                        ),
                      ),
                    );
                  }
                }
              }
            },
          ),
        ),
        _PreferenceSelector(
          label: l10n.preferencesRegionalFormat,
          child: DropdownButton<String>(
            isExpanded: true,

            value: controller.regionalFormat,
            items: [
              DropdownMenuItem(
                value: 'system',
                child: Text(l10n.preferencesSystemDefault),
              ),
              for (final region in formats)
                DropdownMenuItem(value: region, child: Text(region)),
            ],
            onChanged: (value) async {
              if (value != null) {
                try {
                  await controller.setRegionalFormat(value);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Builder(
                          builder: (snackContext) => Text(
                            AppLocalizations.of(snackContext)!
                                .preferencesSaveFailed,
                          ),
                        ),
                      ),
                    );
                  }
                }
              }
            },
          ),
        ),
      ],
    );
  }
}

/// Keeps translated labels and controls independent of horizontal space.
class _PreferenceSelector extends StatelessWidget {
  const _PreferenceSelector({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}
