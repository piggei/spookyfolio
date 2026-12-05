import 'package:material_ui/material_ui.dart';

/// Preserves a confirmed EDIT/DELETE outcome on system Back, like CREATE.
/// Explicit pop results retain precedence; pending/failed operations return null.
class ActivityMutationRoute extends MaterialPageRoute<String> {
  ActivityMutationRoute({required super.builder, required this.result});

  final String? Function() result;

  @override
  String? get currentResult => result();
}
