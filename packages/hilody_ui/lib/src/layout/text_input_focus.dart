import 'package:flutter/widgets.dart';

/// Whether a text input has focus, so plain keys and arrows belong to it.
bool textInputFocused() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null) return false;
  return ctx.widget is EditableText ||
      ctx.findAncestorWidgetOfExactType<EditableText>() != null;
}
