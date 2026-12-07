import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local UI preferences, independent of authentication and financial data.
class AppLocaleController extends ChangeNotifier {
  AppLocaleController({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const languageKey = 'spookyfolio.language';
  static const regionalFormatKey = 'spookyfolio.regionalFormat';
  static const languages = {
    'en',
    'it',
    'ca',
    'de',
    'es',
    'fr',
    'ja',
    'ko',
    'nl',
    'pl',
    'pt',
    'tr',
    'uk',
    'zh',
  };
  final SharedPreferencesAsync _preferences;
  String _language = 'system';
  String _region = 'system';
  bool _disposed = false;
  Future<void> _queue = Future<void>.value();

  String get language => _language;
  String get regionalFormat => _region;
  Locale? get locale => _language == 'system' ? null : Locale(_language);
  Locale? get regionalLocale =>
      _region == 'system' ? null : _parseRegion(_region);

  static Locale? _parseRegion(String value) {
    final match = RegExp(r'^([a-z]{2,3})-([A-Z]{2})$').firstMatch(value);
    if (match == null || !kMaterialSupportedLanguages.contains(match[1])) {
      return null;
    }
    return Locale(match[1]!, match[2]);
  }

  Future<void> _serialize(Future<void> Function() action) {
    final next = _queue.then((_) async {
      if (!_disposed) await action();
    });
    _queue = next.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return next;
  }

  Future<void> load() => _serialize(() async {
    try {
      final language = await _preferences.getString(languageKey);
      final region = await _preferences.getString(regionalFormatKey);
      if (_disposed) return;
      _language = languages.contains(language) ? language! : 'system';
      _region = region != null && _parseRegion(region) != null
          ? region
          : 'system';
      notifyListeners();
    } catch (_) {
      // Unavailable preferences must not prevent startup.
    }
  });

  Future<void> setLanguage(String value) => _serialize(() async {
    if (value != 'system' && !languages.contains(value)) {
      throw ArgumentError.value(value);
    }
    if (value == _language) return;
    await _preferences.setString(languageKey, value);
    if (_disposed) return;
    _language = value;
    notifyListeners();
  });

  Future<void> setRegionalFormat(String value) => _serialize(() async {
    if (value != 'system' && _parseRegion(value) == null) {
      throw ArgumentError.value(value);
    }
    if (value == _region) return;
    await _preferences.setString(regionalFormatKey, value);
    if (_disposed) return;
    _region = value;
    notifyListeners();
  });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
