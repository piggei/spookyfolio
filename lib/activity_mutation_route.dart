import 'package:material_ui/material_ui.dart';

/// Preserves confirmed or uncertain EDIT/DELETE outcomes on system Back.
/// Explicit pop results retain precedence; pending/rejected operations return null.
class ActivityMutationRoute extends MaterialPageRoute<String> {
  ActivityMutationRoute({required super.builder, required this.result});

  final String? Function() result;

  @override
  String? get currentResult => result();
}
