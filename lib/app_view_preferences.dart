import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device-local display preferences. Server restrictions always take priority.
class AppViewPreferences extends ChangeNotifier {
  AppViewPreferences({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const presentationKey = 'spookyfolio.forcePresentation';
  static const zenKey = 'spookyfolio.forceZen';
  final SharedPreferencesAsync _preferences;
  bool _presentation = false;
  bool _zen = false;
  bool _disposed = false;
  Future<void> _queue = Future<void>.value();

  bool get forcePresentation => _presentation;
  bool get forceZen => _zen;

  bool presentationEnabled(bool serverEnabled) =>
      serverEnabled || _presentation;
  bool zenEnabled(bool serverEnabled) => serverEnabled || _zen;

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
      final presentation = await _preferences.getBool(presentationKey);
      final zen = await _preferences.getBool(zenKey);
      if (_disposed) return;
      _presentation = presentation ?? false;
      _zen = zen ?? false;
      notifyListeners();
    } catch (_) {
      // Unavailable preferences do not change server restrictions.
    }
  });

  Future<void> setPresentation(bool value) => _serialize(() async {
    if (value == _presentation) return;
    await _preferences.setBool(presentationKey, value);
    if (_disposed) return;
    _presentation = value;
    notifyListeners();
  });

  Future<void> setZen(bool value) => _serialize(() async {
    if (value == _zen) return;
    await _preferences.setBool(zenKey, value);
    if (_disposed) return;
    _zen = value;
    notifyListeners();
  });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
