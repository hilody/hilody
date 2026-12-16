import 'package:flutter/widgets.dart';

/// Marks a control that Space presses itself (an icon button, a segment, a
/// chip, a choice row or card), so the shell's Space = play / pause leaves the
/// key alone while focus is inside it ([primaryFocusInsideKIconButton]).
class KIconButtonScope extends InheritedWidget {
  const KIconButtonScope({super.key, required super.child});

  @override
  bool updateShouldNotify(KIconButtonScope oldWidget) => false;
}

/// True when the primary focus sits inside a control marked by
/// [KIconButtonScope].
bool primaryFocusInsideKIconButton() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context != null &&
      context.getInheritedWidgetOfExactType<KIconButtonScope>() != null;
}
