import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// False when an ancestor [Offstage] hides the page (the desktop shell does
/// this under Now Playing; tickers and focus stay on, so they cannot tell).
bool kFastScrollOnScreen(BuildContext context) {
  RenderObject? o = context.findRenderObject();
  if (o == null || !o.attached) return false;
  for (; o != null; o = o.parent) {
    if (o is RenderOffstage && o.offstage) return false;
  }
  return true;
}

/// Focus is somewhere keys may mean "the list": nowhere, in a scope that is
/// this page's or one above it (the shell), not in a text field, and not in a
/// dialog or sheet (a scope that does not contain this page).
bool kFastScrollFocusAllows(FocusScopeNode? mine) {
  final focus = FocusManager.instance.primaryFocus;
  if (focus == null) return true;
  final ctx = focus.context;
  if (ctx != null &&
      (ctx.widget is EditableText ||
          ctx.findAncestorWidgetOfExactType<EditableText>() != null)) {
    return false;
  }
  final scope = focus.nearestScope;
  return mine == null ||
      scope == null ||
      scope == mine ||
      mine.ancestors.contains(scope);
}

/// Home / End belong to the list when focus is nowhere, on a scope, on the
/// list's own node or inside it; a tab bar or a slider that takes them keeps
/// them.
bool kFastScrollHomeEndOk(FocusNode list) {
  final focus = FocusManager.instance.primaryFocus;
  return focus == null ||
      focus is FocusScopeNode ||
      focus == list ||
      list.descendants.contains(focus);
}
