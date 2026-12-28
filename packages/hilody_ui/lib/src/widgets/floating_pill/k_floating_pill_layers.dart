import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import 'k_floating_pill_motion.dart';
import 'k_floating_pill_mover.dart';
import 'k_floating_pill_recognizer.dart';

/// What the pill answers to: the group's semantics and keys, the one gesture
/// recognizer, and the finger count. [reach] widens the touch area.
class KPillInput extends StatelessWidget {
  const KPillInput({
    super.key,
    required this.semanticLabel,
    required this.reach,
    required this.onFocusChange,
    required this.onKeyEvent,
    required this.onFingerDown,
    required this.onFingerUp,
    required this.setUp,
    required this.child,
  });

  final String semanticLabel;
  final EdgeInsets reach;
  final ValueChanged<bool> onFocusChange;
  final FocusOnKeyEventCallback onKeyEvent;
  final VoidCallback onFingerDown;
  final VoidCallback onFingerUp;
  final void Function(KPillRecognizer recognizer) setUp;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: semanticLabel,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: onFocusChange,
      onKeyEvent: onKeyEvent,
      // A touch on the pill is not a tap outside a text field.
      child: TextFieldTapRegion(
        child: Listener(
          onPointerDown: (_) => onFingerDown(),
          onPointerUp: (_) => onFingerUp(),
          onPointerCancel: (_) => onFingerUp(),
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            gestures: {
              KPillRecognizer:
                  GestureRecognizerFactoryWithHandlers<KPillRecognizer>(
                    () => KPillRecognizer(debugOwner: this),
                    setUp,
                  ),
            },
            child: Padding(padding: reach, child: child),
          ),
        ),
      ),
    ),
  );
}

/// Puts [child] where [box] says, and takes it out of reach while [hidden]
/// without taking it out of the tree. A move rebuilds nothing below.
class KPillPlace extends StatelessWidget {
  const KPillPlace({
    super.key,
    required this.box,
    required this.reach,
    required this.hidden,
    required this.opacity,
    required this.child,
    this.instant = false,
  });

  final ValueNotifier<PillBox?> box;
  final EdgeInsets reach;
  final bool hidden;
  final bool instant;
  final double opacity;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: hidden,
    child: ExcludeFocus(
      excluding: hidden,
      child: ExcludeSemantics(
        excluding: hidden,
        child: Align(
          alignment: Alignment.topLeft,
          child: ValueListenableBuilder(
            valueListenable: box,
            child: AnimatedOpacity(
              opacity: hidden ? 0 : opacity,
              duration: instant
                  ? Duration.zero
                  : KMotion.duration(context, KPillFeel.fade),
              child: child,
            ),
            builder: (context, box, child) => Transform.translate(
              offset: Offset(box!.x - reach.left, box.y),
              child: SizedBox(
                width: box.width + reach.horizontal,
                height: KPillGeometry.height,
                child: child,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
