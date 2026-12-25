import 'package:material_ui/material_ui.dart';

/// Focuses the text field under [scope] once it is built. The field's own
/// autofocus yields while another widget holds focus (the toggle just
/// pressed), so typing would go to the list's type-to-jump. As
/// `LibraryListFrame` does for the list tabs.
void focusFilterField(FocusNode scope, {required bool Function() stillOpen}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!stillOpen()) return;
    scope.traversalDescendants
        .where(
          (n) =>
              n.canRequestFocus &&
              // reuse-ok: text-input-focus: finds the field to focus
              n.context?.findAncestorWidgetOfExactType<EditableText>() != null,
        )
        .firstOrNull
        ?.requestFocus();
  });
}
