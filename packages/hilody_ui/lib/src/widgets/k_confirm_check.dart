import 'package:material_ui/material_ui.dart';

import '../tokens/k_layout.dart';
import '../tokens/k_space.dart';
import 'k_destructive_button.dart';
import 'k_dialog.dart';
import 'selection_row.dart';

/// Returns the check state on confirmation, or null on Cancel, Back, Escape
/// or a tap outside the dialog.
///
/// [details] follows [message]. The row starts at [initial] and switches the
/// action from [confirmLabel] to [confirmLabelChecked] when checked.
/// [destructive] applies to both states. [destructiveWhenChecked] makes just
/// the checked action destructive. Either flag gives Cancel initial focus.
Future<({bool checked})?> confirmWithCheck(
  BuildContext context, {
  required String title,
  required String message,
  String? details,
  required String checkLabel,
  String? checkSubtitle,
  required String confirmLabel,
  required String confirmLabelChecked,
  bool destructive = false,
  bool destructiveWhenChecked = false,
  bool initial = false,
}) {
  var checked = initial;
  const inset = KSpace.x6;
  return showKDialog<({bool checked})>(
    context,
    // AlertDialog applies its own inset inside the route's width cap.
    maxWidth: KLayout.dialog + 2 * inset,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void confirm() => Navigator.of(context).pop((checked: checked));
        final instant = MediaQuery.disableAnimationsOf(context);
        final label = Text(checked ? confirmLabelChecked : confirmLabel);
        Widget buildRow(BuildContext context) => SelectionRow(
          // Recreate the implicit tint animation at its end state
          // and keep keyboard focus on the replacement row.
          key: instant ? ValueKey(checked) : null,
          multi: true,
          selected: checked,
          title: Text(checkLabel),
          subtitle: checkSubtitle == null ? null : Text(checkSubtitle),
          onTap: () {
            final row = Focus.of(context);
            if (instant && row.hasFocus) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted) {
                  row.traversalDescendants.firstOrNull?.requestFocus();
                }
              });
            }
            setState(() => checked = !checked);
          },
        );

        return FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: AlertDialog(
            insetPadding: const EdgeInsets.all(inset),
            constraints: const BoxConstraints.tightFor(width: KLayout.dialog),
            scrollable: true,
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: KSpace.x3,
              children: [
                Text(message),
                if (details != null) Text(details),
                FocusTraversalOrder(
                  order: const NumericFocusOrder(2),
                  child: Focus(
                    canRequestFocus: false,
                    child: Builder(builder: buildRow),
                  ),
                ),
              ],
            ),
            actions: [
              FocusTraversalOrder(
                order: const NumericFocusOrder(1),
                child: TextButton(
                  autofocus: destructive || destructiveWhenChecked,
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    MaterialLocalizations.of(context).cancelButtonLabel,
                  ),
                ),
              ),
              FocusTraversalOrder(
                order: const NumericFocusOrder(3),
                child: destructive || (checked && destructiveWhenChecked)
                    ? KDestructiveButton(onPressed: confirm, child: label)
                    : FilledButton(onPressed: confirm, child: label),
              ),
            ],
          ),
        );
      },
    ),
  );
}
