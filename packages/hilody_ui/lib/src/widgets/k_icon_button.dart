import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_icon_size.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_icon_button_colors.dart';
import 'k_icon_button_face.dart';
import 'k_icon_button_pulse.dart';
import 'k_icon_button_scope.dart';

/// Shape of a [KIconButton]'s target.
enum KIconButtonShape {
  /// The icon plus its padding.
  standard,

  /// A round 40 dp target with a 10 % press layer (the ring button of the
  /// sleep timer); [KIconButton.padding] is ignored.
  circle,
}

/// The pointers a hold is for, where a mouse opens menus with its right button.
const Set<PointerDeviceKind> kHoldDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  // Voice Access and other tools send touches without a kind.
  PointerDeviceKind.unknown,
};

/// Light icon button: the icon plus its [padding], no disc and no 48 dp box
/// (width = icon + horizontal padding, height = icon + vertical padding).
///
/// Colour: [color], else the nearest [KIconButtonColors], else
/// `onSurfaceVariant`; `onSurface` under the mouse; [selectedColor] (else
/// primary) while [selected]; `onSurface` at 38 % when [onPressed] is null.
/// A press dims the icon to half and holds it for at least 100 ms, then fades
/// it back over `KMotion.press`. Enter, NumpadEnter, Space and Select
/// activate it through the app's default `ActivateIntent`; a 2 dp ring shows
/// only when focus came from the keyboard. A long press fires [onLongPress],
/// or shows the tooltip when there is none. Semantics: one button node
/// labelled [semanticLabel] (else [tooltip]), toggled when [selected] is set.
/// Filled and tonal icon buttons are the Material ones.
class KIconButton extends StatefulWidget {
  const KIconButton({
    super.key,
    this.icon,
    this.child,
    required this.tooltip,
    this.semanticLabel,
    required this.onPressed,
    this.onLongPress,
    this.touchHoldOnly = false,
    this.customSemanticsActions,
    this.selected,
    this.selectedIcon,
    this.size = KIconSize.md,
    this.color,
    this.selectedColor,
    this.emphasis = KIconEmphasis.normal,
    this.padding = const EdgeInsets.symmetric(horizontal: KSpace.x2),
    this.focusNode,
    this.autofocus = false,
    this.shape = KIconButtonShape.standard,
    this.badgeCount,
    this.badgeDot = false,
    this.badgeSemanticLabel,
    this.busy = false,
    this.ringOnTarget = false,
    this.showTooltip = true,
  }) : assert(
         (icon == null) != (child == null),
         'give exactly one of icon and child',
       ),
       assert(
         !badgeDot || (badgeCount ?? 0) <= 0,
         'give badgeDot or badgeCount, not both',
       );

  @visibleForTesting
  static const badgeDotKey = ValueKey('k-icon-button-badge-dot');

  @visibleForTesting
  static const ringKey = ValueKey('k-icon-button-ring');

  /// Width of a default button: the default icon size plus the default
  /// horizontal padding on each side. Layouts that reserve room for such a
  /// button use this instead of a number of their own.
  static const double defaultWidth = KIconSize.md + 2 * KSpace.x2;

  /// True when the primary focus sits inside a [KIconButton] (the shell lets
  /// Space activate it instead of play/pause).
  static bool ownsPrimaryFocus() => primaryFocusInsideKIconButton();

  /// Marks a Material icon button (a filled or tonal one, or the open state of
  /// a toggle) as an icon button for [ownsPrimaryFocus], so Space presses it
  /// there too instead of toggling playback.
  static Widget yieldSpace({required Widget child}) =>
      KIconButtonScope(child: child);

  /// The glyph. Give this or [child].
  final IconData? icon;

  /// A custom glyph (drawn with the icon size and colour as `IconTheme`).
  final Widget? child;
  final String tooltip;

  /// Spoken label; [tooltip] when null.
  final String? semanticLabel;

  /// Null disables the button.
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  /// [onLongPress] is for [kHoldDevices] only: a mouse button held and let go
  /// is still a press.
  final bool touchHoldOnly;

  /// Extra actions on the button's semantics node (a screen reader's actions
  /// menu), for what a sighted user does with a hold or a right click.
  final Map<CustomSemanticsAction, VoidCallback>? customSemanticsActions;

  /// On/off state; null when the button is not a toggle.
  final bool? selected;

  /// Glyph while [selected] is true; [icon] when null.
  final IconData? selectedIcon;
  final double size;
  final Color? color;
  final Color? selectedColor;

  /// [KIconEmphasis.primary] draws the glyph in `primary` instead of the quiet
  /// default, [KIconEmphasis.destructive] in `error` on hover, press and
  /// focus; an explicit [color] or a [KIconButtonColors] above still wins.
  final KIconEmphasis emphasis;
  final EdgeInsetsGeometry padding;
  final FocusNode? focusNode;
  final bool autofocus;

  /// [KIconButtonShape.circle]: round 40 dp target, press layer, focus ring.
  final KIconButtonShape shape;

  /// Count badge on the top-right of the glyph (an M3 large badge). Null or 0
  /// shows none; above 9 it reads "9+". The count is text, so it grows with
  /// the text scale. Given together with [badgeDot], the dot wins in release
  /// builds (debug builds assert).
  final int? badgeCount;

  /// Small dot badge without a number (an M3 small badge): something is on, the
  /// amount is not told. Not combined with [badgeCount]: in release builds, if both are given the
  /// dot wins (debug builds assert).
  final bool badgeDot;

  /// Said after the label while a badge (count or dot) shows ("3 đang bật"
  /// gives "Lọc, 3 đang bật"); the caller localises it.
  final String? badgeSemanticLabel;

  /// A busy ring of 32 dp goes round the glyph (the play button while a
  /// track loads). The keyboard focus ring is then a round 2 px `onSurface`
  /// ring outside it, and the layout is the same with or without it.
  final bool busy;

  /// The keyboard focus ring goes round the whole target (the glyph and its
  /// [padding]) instead of hugging the glyph, for a button whose content is
  /// wider than its glyph (text beside it). It draws over the target's edge
  /// and moves nothing.
  final bool ringOnTarget;

  /// Shows [tooltip] in a Material [Tooltip] on hover / long press. Set to
  /// false when the button already opens its own hover popover (such as
  /// [KHelpIcon]) while keeping [tooltip] as its accessible name.
  final bool showTooltip;

  @override
  State<KIconButton> createState() => _KIconButtonState();
}

class _KIconButtonState extends State<KIconButton>
    with SingleTickerProviderStateMixin {
  late final KIconButtonPulse _pulse = KIconButtonPulse(
    vsync: this,
    onChanged: () {
      if (mounted) setState(() {});
    },
  );
  bool _hovered = false;
  bool _ring = false;

  bool get _enabled => widget.onPressed != null;

  @override
  void didUpdateWidget(KIconButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled) _pulse.reset();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _setHover(bool value) {
    if (_hovered != value) setState(() => _hovered = value);
  }

  void _setRing(bool value) {
    if (_ring != value) setState(() => _ring = value);
  }

  void _release() =>
      _pulse.release(reduceMotion: MediaQuery.disableAnimationsOf(context));

  // Null without a callback, so the tooltip's own long press wins.
  VoidCallback? get _longPress => widget.onLongPress == null
      ? null
      : () {
          Feedback.forLongPress(context);
          widget.onLongPress!();
        };

  Widget _withTouchHold(Widget target) => widget.touchHoldOnly
      ? GestureDetector(
          behavior: HitTestBehavior.opaque,
          supportedDevices: kHoldDevices,
          onLongPress: _enabled ? _longPress : null,
          child: target,
        )
      : target;

  void _tap() {
    Feedback.forTap(context);
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = resolveKIconButtonColor(
      scheme: scheme,
      colors: KIconButtonColors.maybeOf(context),
      color: widget.color,
      selectedColor: widget.selectedColor,
      selected: widget.selected == true,
      hovered: _hovered && _enabled,
      enabled: _enabled,
      pressed: _pulse.value,
      focused: _ring,
      emphasis: widget.emphasis,
    );
    final hasBadge = (widget.badgeCount ?? 0) > 0 || widget.badgeDot;
    final base = widget.semanticLabel ?? widget.tooltip;
    final label = hasBadge && widget.badgeSemanticLabel != null
        ? '$base, ${widget.badgeSemanticLabel}'
        : base;
    final button = KIconButtonScope(
      child: FocusableActionDetector(
        enabled: _enabled,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        mouseCursor: _enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed?.call();
              return null;
            },
          ),
        },
        onShowFocusHighlight: _setRing,

        // Not onShowHoverHighlight: it stays silent in a dialog opened with the
        // mouse, where ModalFocusPolicy hides the focus highlight.
        child: MouseRegion(
          onEnter: (_) => _setHover(true),
          onExit: (_) => _setHover(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled ? (_) => _pulse.press() : null,
            onTapUp: _enabled ? (_) => _release() : null,
            onTapCancel: _enabled ? _release : null,
            onTap: _enabled ? _tap : null,
            onLongPress: _enabled && !widget.touchHoldOnly ? _longPress : null,
            child: _withTouchHold(
              _TargetRing(
                color: widget.ringOnTarget && _ring ? scheme.primary : null,
                enabled: widget.ringOnTarget,
                child: Padding(
                  padding: widget.shape == KIconButtonShape.circle
                      ? EdgeInsets.zero
                      : widget.padding,
                  child: _withBadge(
                    scheme,
                    KIconButtonFace(
                      circle: widget.shape == KIconButtonShape.circle,
                      fill: scheme.onSurface.withValues(
                        alpha: 0.10 * _pulse.value,
                      ),
                      key: KIconButton.ringKey,
                      icon: widget.selected == true
                          ? widget.selectedIcon ?? widget.icon
                          : widget.icon,
                      size: widget.size,
                      color: color,
                      ring: _ring && !widget.ringOnTarget
                          ? (widget.busy ? scheme.onSurface : scheme.primary)
                          : null,
                      busy: widget.busy,
                      busyShape: busyShapeDiameter(widget.size, widget.padding),
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      container: true,
      button: true,
      enabled: _enabled,
      label: label,
      toggled: widget.selected,
      customSemanticsActions: _enabled ? widget.customSemanticsActions : null,
      child: widget.showTooltip
          ? Tooltip(
              message: widget.tooltip,
              excludeFromSemantics: true,
              child: button,
            )
          : button,
    );
  }

  Widget _withBadge(ColorScheme scheme, Widget face) {
    final count = widget.badgeCount ?? 0;
    if (widget.badgeDot) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          face,
          PositionedDirectional(
            top: -KSpace.x1,
            end: -KSpace.x2,
            child: ExcludeSemantics(
              child: DecoratedBox(
                key: KIconButton.badgeDotKey,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                ),
                child: const SizedBox.square(dimension: 6),
              ),
            ),
          ),
        ],
      );
    }
    if (count <= 0) return face;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        face,
        PositionedDirectional(
          top: -KSpace.x1,
          end: -KSpace.x2,
          child: ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                child: Center(
                  widthFactor: 1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      count > 9 ? '9+' : '$count',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Draws the focus ring over the edge of the whole target when [enabled]
/// (without taking any room); otherwise passes [child] through.
class _TargetRing extends StatelessWidget {
  const _TargetRing({
    required this.color,
    required this.enabled,
    required this.child,
  });

  final Color? color;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: KRadius.sm,
        border: Border.all(width: 2, color: color ?? const Color(0x00000000)),
      ),
      child: child,
    );
  }
}
