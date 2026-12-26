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

/// The title of a dialog or sheet, announced as a heading, with a close control
/// appended on the desktop. Anchored panels and mobile option sheets keep the
/// original layout. [align] places the close control against a tall title.
Widget kModalTitleRow(
  BuildContext context,
  Widget title, {
  bool compact = false,
  bool busy = false,
  String? closeTooltip,
  CrossAxisAlignment align = CrossAxisAlignment.center,
}) {
  // Its own node, or the flag lands on the whole dialog.
  final heading = Semantics(container: true, header: true, child: title);
  if (compact || FormFactor.of(context) != FormFactor.desktop) return heading;
  return Row(
    crossAxisAlignment: align,
    children: [
      Expanded(child: heading),
      kModalCloseButton(context, tooltip: closeTooltip, busy: busy),
    ],
  );
}
