import 'package:material_ui/material_ui.dart';

import 'activity_editor_result.dart';

/// Returns the confirmed CREATE outcome when popped without an explicit result.
///
/// Explicit Navigator.pop(result) values retain their normal precedence.
class ActivityCreateRoute extends MaterialPageRoute<ActivityEditorResult> {
  ActivityCreateRoute({required super.builder, required this.result});

  final ActivityEditorResult? Function() result;

  @override
  ActivityEditorResult? get currentResult => result();
}
