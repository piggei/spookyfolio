import 'package:material_ui/material_ui.dart';

import 'l10n/generated/app_localizations.dart';

/// Application and framework localization delegates.
const appLocalizationDelegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];
