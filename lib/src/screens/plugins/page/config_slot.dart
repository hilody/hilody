import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/plugin_page_location.dart';

/// Where the "Cài đặt của plugin" form sits on the page: between Chi tiết
/// and Kết nối. It is the reveal target [pluginPageConfigSection]: a link
/// with `?section=config` or the error band's [Mở cấu hình] scrolls to it and
/// pulses the form's one section. Hidden (a plugin with no `config` builds
/// none) by the page, not here.
class ConfigSlot extends StatelessWidget {
  const ConfigSlot({super.key, required this.child});

  /// The settings form: exactly one section.
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      KRevealTarget(id: pluginPageConfigSection, child: child);
}
