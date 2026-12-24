import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DisplayPreference { followServer, enabled, disabled }

/// Local display choices never grant server permissions.
class AppViewPreferences extends ChangeNotifier {
  AppViewPreferences({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const presentationKey = 'spookyfolio.forcePresentation';
  static const zenKey = 'spookyfolio.forceZen';
  static const showPnlKey = 'spookyfolio.showPnl';
  static const showTargetsKey = 'spookyfolio.showTargets';
  final SharedPreferencesAsync _preferences;
  DisplayPreference _presentation = DisplayPreference.followServer;
  DisplayPreference _zen = DisplayPreference.followServer;
  bool _showPnl = true;
  bool _showTargets = true;
  bool _disposed = false;
  Future<void> _queue = Future<void>.value();

  bool get showPnl => _showPnl;
  bool get showTargets => _showTargets;

  DisplayPreference get presentationChoice => _presentation;
  DisplayPreference get zenChoice => _zen;
  bool get forcePresentation => _presentation == DisplayPreference.enabled;
  bool get forceZen => _zen == DisplayPreference.enabled;

  bool presentationEnabled(bool serverEnabled) =>
      serverEnabled || forcePresentation;
  bool zenEnabled(bool serverEnabled) => switch (_zen) {
    DisplayPreference.followServer => serverEnabled,
    DisplayPreference.enabled => true,
    DisplayPreference.disabled => false,
  };

  Future<DisplayPreference> _loadChoice(String key) async {
    final stored = await _preferences.getString('$key.choice');
    for (final choice in DisplayPreference.values) {
      if (choice.name == stored) return choice;
    }
    return await _preferences.getBool(key) == true
        ? DisplayPreference.enabled
        : DisplayPreference.followServer;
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
      final presentation = await _loadChoice(presentationKey);
      final zen = await _loadChoice(zenKey);
      if (_disposed) return;
      _presentation = presentation;
      _zen = zen;
      notifyListeners();
    } catch (_) {
      // Unavailable preferences do not change server restrictions.
    }

    var navigationChanged = false;

    try {
      final value = await _preferences.getBool(showPnlKey) ?? true;
      if (_disposed) return;
      navigationChanged = value != _showPnl;
      _showPnl = value;
    } catch (_) {
      // Preserve the current local navigation preference.
    }

    try {
      final value = await _preferences.getBool(showTargetsKey) ?? true;
      if (_disposed) return;
      navigationChanged = navigationChanged || value != _showTargets;
      _showTargets = value;
    } catch (_) {
      // Preserve the current local navigation preference.
    }

    if (!_disposed && navigationChanged) notifyListeners();
  });

  Future<void> setPresentation(bool value) => setPresentationChoice(
    value ? DisplayPreference.enabled : DisplayPreference.followServer,
  );

  Future<void> setZen(bool value) => setZenChoice(
    value ? DisplayPreference.enabled : DisplayPreference.followServer,
  );

  Future<void> setPresentationChoice(DisplayPreference value) =>
      _serialize(() async {
        if (value == _presentation) return;
        await _preferences.setString('$presentationKey.choice', value.name);
        if (_disposed) return;
        _presentation = value;
        notifyListeners();
      });

  Future<void> setZenChoice(DisplayPreference value) => _serialize(() async {
    if (value == _zen) return;
    await _preferences.setString('$zenKey.choice', value.name);
    if (_disposed) return;
    _zen = value;
    notifyListeners();
  });

  Future<void> setShowPnl(bool value) => _serialize(() async {
    if (value == _showPnl) return;
    await _preferences.setBool(showPnlKey, value);
    if (_disposed) return;
    _showPnl = value;
    notifyListeners();
  });

  Future<void> setShowTargets(bool value) => _serialize(() async {
    if (value == _showTargets) return;
    await _preferences.setBool(showTargetsKey, value);
    if (_disposed) return;
    _showTargets = value;
    notifyListeners();
  });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
