import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../k_floating_block.dart';
import '../k_focus_ring.dart';
import '../k_icon_button.dart';
import 'k_floating_pill_motion.dart';

/// The pill as drawn: the round cover and the buttons on a floating block.
/// Gestures are the pill's recognizer's; this holds the cover's keyboard and
/// screen reader side. Always laid out at its full width and cut by the block.
class KPillFace extends StatefulWidget {
  const KPillFace({
    super.key,
    required this.cover,
    required this.actions,
    required this.tucked,
    required this.coverLabel,
    required this.coverHoldLabel,
    required this.onCoverTap,
    required this.onCoverHold,
    this.tint,
  });

  final KFloatingTint? tint;

  final Widget cover;
  final List<Widget> actions;
  final bool tucked;
  final String coverLabel;
  final String coverHoldLabel;
  final VoidCallback onCoverTap;
  final VoidCallback onCoverHold;

  @override
  State<KPillFace> createState() => _KPillFaceState();
}

class _KPillFaceState extends State<KPillFace> {
  static const _radius = BorderRadius.all(
    Radius.circular(KPillGeometry.height / 2),
  );

  bool _ring = false;

  @override
  Widget build(BuildContext context) {
    final width = KPillGeometry.width(widget.actions.length);
    final cover = Semantics(
      container: true,
      button: true,
      label: widget.coverLabel,
      onTap: widget.onCoverTap,
      customSemanticsActions: widget.tucked
          ? null
          : {
              CustomSemanticsAction(label: widget.coverHoldLabel):
                  widget.onCoverHold,
            },
      child: KIconButton.yieldSpace(
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onCoverTap();
                return null;
              },
            ),
          },
          onShowFocusHighlight: (value) => setState(() => _ring = value),
          child: KFocusRing(
            focused: _ring,
            radius: _radius,
            child: SizedBox.square(
              dimension: KPillGeometry.cover,
              child: ClipOval(child: ExcludeSemantics(child: widget.cover)),
            ),
          ),
        ),
      ),
    );
    return KFloatingBlock(
      borderRadius: _radius,
      tint: widget.tint,
      clipBehavior: Clip.antiAlias,
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: width,
        maxWidth: width,
        child: Row(
          // The geometry is in screen left and right, like the edges.
          textDirection: TextDirection.ltr,
          children: [
            const SizedBox(width: KPillGeometry.end),
            cover,
            const SizedBox(width: KPillGeometry.end),
            for (final action in widget.actions)
              // A tucked pill shows the cover alone: its buttons take no
              // touch, no focus and are not read out.
              ExcludeFocus(
                excluding: widget.tucked,
                child: Visibility(
                  visible: !widget.tucked,
                  maintainState: true,
                  maintainAnimation: true,
                  maintainSize: true,
                  child: SizedBox(
                    width: KPillGeometry.action,
                    height: KPillGeometry.height,
                    child: Center(child: action),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
