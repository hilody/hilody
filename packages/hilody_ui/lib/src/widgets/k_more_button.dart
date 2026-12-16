import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_space.dart';
import 'k_icon_button.dart';

/// Tells a button's `onPressed` whether the button was activated with the
/// keyboard (Enter, Space): [builder] gets a function that answers it, to call
/// inside `onPressed`. A pointer press resets the answer to false.
class ViaKeyboardTracker extends StatefulWidget {
  const ViaKeyboardTracker({super.key, required this.builder});

  final Widget Function(BuildContext context, bool Function() viaKeyboard)
  builder;

  @override
  State<ViaKeyboardTracker> createState() => _ViaKeyboardTrackerState();
}

class _ViaKeyboardTrackerState extends State<ViaKeyboardTracker> {
  /// Set by an activation key going down on the button, cleared by its key up
  /// or any pointer press.
  bool _byKey = false;

  static final _activation = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.select,
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_activation.contains(event.logicalKey)) {
      _byKey = event is! KeyUpEvent;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _byKey = false,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: widget.builder(context, () => _byKey),
    ),
  );
}

/// The ⋮ button of a row, card or page: a [KIconButton] (small icon, padding
/// 8 each way so the slot is easy to hit; [large] for a page hero: a medium
/// icon with padding 12; [header] beside the medium buttons of a page or
/// panel header). [onPressed] is told whether the button was activated with
/// the keyboard, so the menu it opens can focus its first row.
class KMoreButton extends StatelessWidget {
  const KMoreButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    this.large = false,
    this.header = false,
  });

  final String tooltip;

  /// A medium icon in a 48 dp box, for a page's hero row.
  final bool large;

  /// A medium icon with padding 8, the size of the other header buttons.
  final bool header;
  final void Function({required bool viaKeyboard}) onPressed;

  @override
  Widget build(BuildContext context) => ViaKeyboardTracker(
    builder: (context, viaKeyboard) => KIconButton(
      tooltip: tooltip,
      size: large || header ? KIconSize.md : KIconSize.sm,
      padding: EdgeInsets.all(large ? KSpace.x3 : KSpace.x2),
      onPressed: () => onPressed(viaKeyboard: viaKeyboard()),
      icon: KIcons.moreVert,
    ),
  );
}
