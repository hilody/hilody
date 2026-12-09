import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

/// A value with icon buttons (the file path, the web link of an online song):
/// on the desktop shell the buttons sit at the end of the line, on touch
/// shells they get a row of their own under the value, aligned to the end.
/// [note] sits between the value and the touch buttons.
KInfoRow songInfoButtonRow(
  BuildContext context, {
  required String label,
  required Widget value,
  required List<Widget> buttons,
  Widget? note,
}) {
  final desktop = FormFactor.of(context) == FormFactor.desktop;
  return KInfoRow(
    label: label,
    trailing: desktop
        ? Row(mainAxisSize: MainAxisSize.min, children: buttons)
        : null,
    valueWidget: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        value,
        ?note,
        if (!desktop)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Row(mainAxisSize: MainAxisSize.min, children: buttons),
          ),
      ],
    ),
  );
}

/// The value text of a [songInfoButtonRow]: selectable on the desktop shell,
/// wraps anywhere when too long.
Widget songInfoLongValue(BuildContext context, String text, {TextStyle? base}) {
  final desktop = FormFactor.of(context) == FormFactor.desktop;
  final theme = Theme.of(context);
  final style =
      (base ??
              (desktop
                  ? theme.textTheme.bodyMedium
                  : theme.textTheme.bodySmall))
          ?.copyWith(fontWeight: FontWeight.w500);
  return desktop
      ? SelectableText(text, style: style)
      : Text(text, style: style);
}
