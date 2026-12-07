import 'package:material_ui/material_ui.dart';

import 'app_locale_controller.dart';

class RegionalFormatScope extends InheritedNotifier<AppLocaleController> {
  const RegionalFormatScope({
    super.key,
    required AppLocaleController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppLocaleController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<RegionalFormatScope>()
      ?.notifier;
}
