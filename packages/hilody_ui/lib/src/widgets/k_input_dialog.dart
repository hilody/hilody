import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_space.dart';
import 'form/k_text_field_row.dart';
import 'k_modal_title.dart';
import 'picker_frame.dart';

/// A question with text input, inside showKDialog. When the keyboard leaves
/// too little room for a card, share one line between title and actions and
/// give the field the full remaining width. Keep the route and its busy lock.
class KInputDialog extends StatefulWidget {
  const KInputDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.scrollable = false,
    this.busy = false,
    this.actionsAlignment,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;
  final bool scrollable;

  /// How the card lays out [actions]; null = the theme's.
  final MainAxisAlignment? actionsAlignment;

  /// The dialog is saving and cannot close: its close button is off.
  final bool busy;

  @override
  State<KInputDialog> createState() => _KInputDialogState();
}

class _KInputDialogState extends State<KInputDialog> {
  // Reparent the live edit (including focus, selection and IME composition)
  // when the keyboard crosses the threshold in either direction.
  final _edit = GlobalKey();

  // Material 3 card: two 24 dp outside insets, 24 + 28 title, 16 + field
  // + one 24 dp helper/counter line + 24 content bottom, 48 + 24 actions.
  static const _cardHeight =
      2 * KSpace.x6 +
      KSpace.x6 +
      28 +
      KSpace.x4 +
      KTextFieldRow.height +
      KSpace.x6 +
      KSpace.x6 +
      KLayout.minTarget +
      KSpace.x6;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final edit = KeyedSubtree(key: _edit, child: widget.content);
    // showKDialog's SafeArea has already removed the system padding.
    return LayoutBuilder(
      builder: (context, bounds) {
        if (FormFactor.of(context) == FormFactor.desktop ||
            keyboard == 0 ||
            bounds.maxHeight - keyboard >= _cardHeight) {
          return AlertDialog(
            title: kModalTitleRow(context, widget.title, busy: widget.busy),
            titleTextStyle: pickerTitleStyle(Theme.of(context).textTheme),
            content: edit,
            actions: widget.actions,
            actionsAlignment: widget.actionsAlignment,
            scrollable: widget.scrollable,
          );
        }
        return Dialog.fullscreen(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: KSpace.x2,
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        namesRoute: true,
                        child: DefaultTextStyle(
                          style: pickerTitleStyle(Theme.of(context).textTheme)!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          child: widget.title,
                        ),
                      ),
                    ),
                    ...widget.actions,
                  ],
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: KSpace.x2),
                    child: edit,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
