import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Android's text handles, without the taps on a hidden one: Flutter hides the
/// caret's handle by opacity alone, so while the user types it still takes the
/// taps on what is under the caret (the Send button). Null elsewhere: the
/// field's own.
TextSelectionControls? get composerSelectionControls =>
    defaultTargetPlatform == TargetPlatform.android ? _controls : null;

final _controls = _Controls();

class _Controls extends MaterialTextSelectionControls
    with TextSelectionHandleControls {
  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textHeight, [
    VoidCallback? onTap,
  ]) {
    final handle = super.buildHandle(context, type, textHeight, onTap);
    return Builder(
      builder: (context) {
        final fade = context.findAncestorWidgetOfExactType<FadeTransition>();
        if (fade == null) return handle;
        return AnimatedBuilder(
          animation: fade.opacity,
          builder: (context, child) =>
              IgnorePointer(ignoring: fade.opacity.value == 0, child: child),
          child: handle,
        );
      },
    );
  }
}
