import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../layout/form_factor.dart';
import 'k_busy_modal_scope.dart';
import 'k_icon_button.dart';

/// The trailing action of a dialog header. Use maybePop so discard guards
/// and active writes are respected just as they are for Back.
KIconButton kModalCloseButton(
  BuildContext context, {
  String? tooltip,
  bool busy = false,
  VoidCallback? onClose,
}) => KIconButton(
  icon: KIcons.close,
  tooltip: tooltip ?? MaterialLocalizations.of(context).closeButtonTooltip,
  onPressed: busy || KBusyModalScope.of(context)
      ? null
      : onClose ?? () => Navigator.of(context).maybePop(),
);

/// Append a close control to a desktop dialog title. Anchored panels and
/// mobile option sheets keep the original title and its layout.
Widget kModalTitleRow(
  BuildContext context,
  Widget title, {
  bool compact = false,
  bool busy = false,
}) {
  if (compact || FormFactor.of(context) != FormFactor.desktop) return title;
  return Row(
    children: [
      Expanded(child: title),
      kModalCloseButton(context, busy: busy),
    ],
  );
}
