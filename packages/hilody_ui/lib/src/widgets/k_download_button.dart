import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../layout/form_factor.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_motion.dart';
import 'k_icon_button.dart';
import 'k_icon_button_colors.dart';

/// The one button at the end of a downloadable row: download, update, retry or
/// delete, and [KDownloadButton.running] while the package comes in. Always one
/// square of the shell's minimum target, and one widget type for every state,
/// so keyboard focus stays on it when the state changes.
///
/// A held tap or key only ever runs the action of the state it started in.
class KDownloadButton extends StatefulWidget {
  const KDownloadButton({
    super.key,
    required IconData this.icon,
    required this.tooltip,
    required VoidCallback this.onPressed,
    this.emphasis = KIconEmphasis.primary,
  }) : value = null,
       _running = false;

  /// A ring, filled to [value] or spinning when null. With [onCancel] it has a
  /// cross in the middle; without one it does nothing and reads as disabled.
  const KDownloadButton.running({
    super.key,
    this.value,
    required this.tooltip,
    VoidCallback? onCancel,
  }) : assert(value == null || (value >= 0 && value <= 1)),
       icon = null,
       onPressed = onCancel,
       emphasis = KIconEmphasis.primary,
       _running = true;

  final IconData? icon;
  final String tooltip;

  /// The action, or the cancel of a running download.
  final VoidCallback? onPressed;
  final KIconEmphasis emphasis;
  final double? value;
  final bool _running;

  @override
  State<KDownloadButton> createState() => _KDownloadButtonState();
}

class _KDownloadButtonState extends State<KDownloadButton> {
  static const double _ringBox = 32;

  static final _activationKeys = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.gameButtonA,
  };

  bool _hovered = false;

  /// The first pointer down on the button, and what it stood for then. Later
  /// pointers change neither.
  int? _pointer;
  Object? _pressedRole;

  /// What a press does now; the words are translated, so they are left out.
  Object get _role => (widget._running, widget.onPressed != null, widget.icon);

  void _press() {
    final pressed = _pressedRole;
    if (pressed == null || pressed == _role) widget.onPressed?.call();
  }

  void _down(PointerEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _pressedRole = _role;
  }

  // The tap is recognised after the pointer-up event, in the same turn.
  void _lift(PointerEvent event) => scheduleMicrotask(() {
    if (_pointer != event.pointer) return;
    _pointer = null;
    _pressedRole = null;
  });

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final scheme = Theme.of(context).colorScheme;
    final target = FormFactor.of(context) == FormFactor.mobile
        ? KLayout.minTarget
        : KLayout.minTargetDesktop;
    final glyph = w._running ? _ringBox : KIconSize.md;
    // Never a null callback for KIconButton: that drops keyboard focus and lets
    // a tap fall through to the row below.
    final blocked = w._running && w.onPressed == null;
    return Semantics(
      container: blocked,
      excludeSemantics: blocked,
      button: blocked ? true : null,
      enabled: blocked ? false : null,
      label: blocked ? w.tooltip : null,
      child: Stack(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _hovered && !blocked
                  ? scheme.onSurface.withValues(alpha: 0.08)
                  : null,
            ),
            child: Listener(
              onPointerDown: _down,
              onPointerUp: _lift,
              onPointerCancel: _lift,
              // A held key repeats: the repeats would run the next state's
              // action.
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                includeSemantics: false,
                onKeyEvent: (_, event) =>
                    event is KeyRepeatEvent &&
                        _activationKeys.contains(event.logicalKey)
                    ? KeyEventResult.handled
                    : KeyEventResult.ignored,
                child: KIconButton(
                  icon: w.icon,
                  tooltip: w.tooltip,
                  onPressed: blocked ? () {} : _press,
                  emphasis: w.emphasis,
                  padding: EdgeInsets.all((target - glyph) / 2),
                  ringOnTarget: true,
                  child: w._running ? _ring(context, scheme) : null,
                ),
              ),
            ),
          ),
          // On top, so its cursor wins over the button's click cursor.
          Positioned.fill(
            child: MouseRegion(
              opaque: false,
              cursor: blocked ? SystemMouseCursors.basic : MouseCursor.defer,
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ring(BuildContext context, ColorScheme scheme) {
    final still = MediaQuery.disableAnimationsOf(context);
    final v = widget.value;
    // reuse-ok: raw-progress: the download button's own ring around its icon
    Widget indicator(double? fill) => CircularProgressIndicator(
      value: fill,
      strokeWidth: 3,
      strokeAlign: CircularProgressIndicator.strokeAlignCenter,
      strokeCap: StrokeCap.round,
      constraints: BoxConstraints.tight(const Size.square(26)),
      padding: EdgeInsets.zero,
      backgroundColor: scheme.secondaryContainer,
      color: scheme.primary,
    );
    final shown = v == null ? (still ? 0.25 : null) : (v < 0.03 ? 0.03 : v);
    return SizedBox.square(
      dimension: _ringBox,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (still || v == null)
            indicator(shown)
          else
            TweenAnimationBuilder<double>(
              tween: Tween(end: shown),
              duration: KMotion.normal,
              builder: (context, t, _) => indicator(t),
            ),
          if (widget.onPressed != null)
            Icon(KIcons.close, size: KIconSize.xs, color: scheme.onSurface),
        ],
      ),
    );
  }
}
