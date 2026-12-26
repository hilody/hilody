import 'package:material_ui/material_ui.dart';

import 'k_modal_title.dart';
import 'picker_frame.dart';

/// The box of a dialog with choices or fields, for `showKDialog`: the picker's
/// title style, the desktop close button (off while [busy]) and [actions].
///
/// The box already scrolls its title and [content] together, so [content] must
/// not wrap itself in a `SingleChildScrollView`.
class KFormDialog extends StatelessWidget {
  const KFormDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.busy = false,
  });

  final String title;
  final Widget content;
  final List<Widget> actions;
  final bool busy;

  @override
  Widget build(BuildContext context) => AlertDialog(
    titleTextStyle: pickerTitleStyle(Theme.of(context).textTheme),
    scrollable: true,
    title: kModalTitleRow(context, Text(title), busy: busy),
    content: content,
    actions: actions,
  );
}
