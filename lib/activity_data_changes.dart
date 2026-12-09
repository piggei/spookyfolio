import 'package:material_ui/material_ui.dart';

import 'activity_editor_result.dart';

/// One invalidation clock per authenticated session. It never writes finances.
class ActivityDataChanges extends ChangeNotifier {
  int _revision = 0;
  int get revision => _revision;

  void confirmed(ActivityEditorResult result) => _invalidate();

  /// The backend may have applied the write. Reload authoritative data without
  /// recording the operation as a confirmed mutation.
  void uncertain() => _invalidate();

  void _invalidate() {
    _revision++;
    notifyListeners();
  }
}

class ActivityDataScope extends InheritedNotifier<ActivityDataChanges> {
  const ActivityDataScope({
    super.key,
    required ActivityDataChanges changes,
    required super.child,
  }) : super(notifier: changes);

  static ActivityDataChanges? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ActivityDataScope>()?.notifier;
}

/// Reuses each view's existing readers; unmounted/lazy views load normally.
/// A new scope is a different session, not an event from the previous one.
mixin ActivityDataObserver<T extends StatefulWidget> on State<T> {
  ActivityDataChanges? _activityChanges;
  int? _activityDataRevision;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final changes = context
        .dependOnInheritedWidgetOfExactType<ActivityDataScope>()
        ?.notifier;
    final changed =
        changes != null &&
        identical(changes, _activityChanges) &&
        changes.revision != _activityDataRevision;
    _activityChanges = changes;
    _activityDataRevision = changes?.revision;
    if (changed) activityDataInvalidated();
  }

  void activityDataInvalidated();
}
