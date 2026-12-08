import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tokens/k_icon_size.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import 'k_bottom_bar.dart';
import 'k_focus_ring.dart';

/// A button of [KBottomBar]: full bar height, the pill and icon centred. The
/// pill is [KLayout.bottomBarPillWidth] wide but never wider than the button
/// minus [KLayout.bottomBarPillGap].
class KBottomBarButton extends StatefulWidget {
  const KBottomBarButton({
    super.key,
    required this.item,
    required this.selected,
    required this.onPressed,
  });

  final KBottomBarItem item;
  final bool selected;
  final VoidCallback onPressed;

  @override
  State<KBottomBarButton> createState() => _KBottomBarButtonState();
}

class _KBottomBarButtonState extends State<KBottomBarButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;
  final FocusNode _focusNode = FocusNode(debugLabel: 'KBottomBarButton');

  void _tap() {
    Feedback.forTap(context);
    widget.onPressed();
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.selected;
    final iconColor = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    // State layer on the pill: 8 % hover, 10 % pressed or focused, in the
    // colour of the icon.
    final layer = _pressed || _focused
        ? 0.10
        : _hovered
        ? 0.08
        : 0.0;
    final base = selected
        ? scheme.secondaryContainer
        : scheme.secondaryContainer.withValues(alpha: 0);
    final pill = Color.alphaBlend(iconColor.withValues(alpha: layer), base);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.fast;

    return Semantics(
      button: true,
      enabled: true,
      selected: selected,
      focusable: true,
      focused: _focused,
      label: widget.item.label,
      excludeSemantics: true,
      onTap: _tap,
      // The screen reader's focus action moves keyboard focus to this button.
      onFocus: _focusNode.requestFocus,
      child: Tooltip(
        message: widget.item.label,
        excludeFromSemantics: true,
        child: FocusableActionDetector(
          focusNode: _focusNode,
          onShowHoverHighlight: (v) => setState(() => _hovered = v),
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          mouseCursor: SystemMouseCursors.click,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _tap();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: _tap,
            child: SizedBox(
              height: double.infinity,
              child: LayoutBuilder(
                builder: (context, box) => Center(
                  child: KFocusRing(
                    focused: _focused,
                    radius: KRadius.full,
                    inset: 2,
                    child: AnimatedContainer(
                      duration: duration,
                      curve: KMotion.emphasized,
                      width: math.min(
                        KLayout.bottomBarPillWidth,
                        box.maxWidth - KLayout.bottomBarPillGap,
                      ),
                      height: KLayout.bottomBarPillHeight,
                      decoration: BoxDecoration(
                        color: pill,
                        borderRadius: KRadius.full,
                      ),
                      child: Center(
                        child: Icon(
                          selected
                              ? widget.item.selectedIcon
                              : widget.item.icon,
                          size: KIconSize.md,
                          color: iconColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
