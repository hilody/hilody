import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_focus_ring.dart';
import '../k_gap.dart';
import '../k_row_fade.dart';
import '../../theme/k_row_colors.dart';

/// Layout shared by the rows inside a setup card: leading widget, title with
/// optional subtitle, trailing widget. 56 dp tall on mobile, 48 on desktop,
/// no background of its own (the card shows through) and no divider.
class SetupRowFrame extends StatefulWidget {
  const SetupRowFrame({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.longPressLabel,
    this.titleStyle,
    this.sharedTrailing = false,
    this.longSubtitle = false,
    this.enabled = true,
    this.comingSoon = false,
    this.soonLabel,
    this.horizontalPadding = KSpace.x4,
    this.minimumHeight,
    this.contentPadding,
  }) : assert(
         !comingSoon || soonLabel != null,
         'a coming-soon row needs its label',
       ),
       assert(
         longPressLabel == null || onLongPress != null,
         'a long-press label needs a long-press action',
       );

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Long press on the row (mobile and desktop); a secondary tap (right click)
  /// runs [onSecondaryTap]. Buttons in [trailing] keep their own gestures: a
  /// long press on them does not reach the row. Wrap a button placed in
  /// [subtitle] in [RowGestureShield].
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;

  /// Name of the [onLongPress] action for screen readers (a custom action).
  final String? longPressLabel;

  /// Defaults to `bodyLarge`.
  final TextStyle? titleStyle;

  /// The trailing widget is wide and may shrink (a value text): it takes two
  /// fifths of the free width, right aligned, instead of its natural width.
  final bool sharedTrailing;

  /// The subtitle may run over many lines: [leading] and [trailing] stay beside
  /// the title instead of the middle of the row.
  final bool longSubtitle;

  /// False dims the row and ignores taps; semantics report it disabled.
  final bool enabled;

  /// A feature that is not built yet: dimmed, never tappable, [soonLabel] in
  /// place of [trailing].
  final bool comingSoon;

  /// Text of the coming-soon marker (the caller localises it).
  final String? soonLabel;

  /// Horizontal padding around the row content; defaults to [KSpace.x4] for
  /// rows inside a [SetupCard]. Pass `0` when the surrounding frame already
  /// supplies the horizontal margin (such as a customise sheet).
  final double horizontalPadding;

  /// Override the setup card spacing for rows embedded in other controls.
  final double? minimumHeight;
  final EdgeInsets? contentPadding;

  /// Minimum row height for the current form factor.
  static double minHeight(BuildContext context) =>
      FormFactor.of(context) == FormFactor.mobile
      ? KLayout.minTarget + KSpace.x2
      : KLayout.minTarget;

  @override
  State<SetupRowFrame> createState() => _SetupRowFrameState();
}

/// Where a row sits in its [SetupCard], so a row at the card's top or bottom
/// edge draws its keyboard ring with the card's rounded corner instead of a
/// square one the card's clip would cut.
class SetupRowSlot extends InheritedWidget {
  const SetupRowSlot({
    super.key,
    required this.first,
    required this.last,
    required super.child,
  });

  final bool first;
  final bool last;

  static SetupRowSlot? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SetupRowSlot>();

  /// Corner radius of the ring: [KRadius.lg] less the 2 dp the ring is drawn
  /// inside the row, at the card's edges only.
  static BorderRadius ringRadius(BuildContext context) {
    final slot = maybeOf(context);
    if (slot == null) return BorderRadius.zero;
    final corner = Radius.circular(KRadius.lg.topLeft.x + ringInsetDp);
    return BorderRadius.vertical(
      top: slot.first ? corner : Radius.zero,
      bottom: slot.last ? corner : Radius.zero,
    );
  }

  /// How far inside the row the ring is drawn (negative = inside): in a card
  /// only, where its edges clip.
  static double ringInset(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SetupRowSlot>() == null
      ? 0
      : ringInsetDp;

  static const double ringInsetDp = -2;

  @override
  bool updateShouldNotify(SetupRowSlot oldWidget) =>
      first != oldWidget.first || last != oldWidget.last;
}

class _SetupRowFrameState extends State<SetupRowFrame> {
  bool _focused = false;

  @override
  void didUpdateWidget(SetupRowFrame old) {
    super.didUpdateWidget(old);
    // A row that stops being tappable no longer has focus to show.
    if (!widget.enabled || widget.comingSoon) _focused = false;
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final brightness = Theme.of(context).brightness;
    final off = !w.enabled || w.comingSoon;
    final pressable = w.onLongPress != null || w.onSecondaryTap != null;
    Widget? trailing;
    if (w.trailing != null) {
      trailing = IconTheme.merge(
        data: IconThemeData(
          color: off
              ? KRowColors.disabledIcon(scheme, brightness)
              : scheme.onSurfaceVariant,
        ),
        child: KRowFade(off: off, child: w.trailing!),
      );
      if (pressable) trailing = RowGestureShield(child: trailing);
    }
    final content = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: w.minimumHeight ?? SetupRowFrame.minHeight(context),
      ),
      child: Padding(
        padding:
            w.contentPadding ??
            EdgeInsets.symmetric(
              horizontal: w.horizontalPadding,
              vertical: KSpace.x2,
            ),
        child: Row(
          crossAxisAlignment: w.longSubtitle
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            if (w.leading != null) ...[
              IconTheme.merge(
                data: IconThemeData(
                  color: off
                      ? KRowColors.disabledIcon(scheme, brightness)
                      : scheme.onSurfaceVariant,
                ),
                child: KRowFade(off: off, child: w.leading!),
              ),
              const KGap(KSpace.x4),
            ],
            Expanded(
              flex: w.sharedTrailing ? 3 : 1,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle.merge(
                    style: (w.titleStyle ?? textTheme.bodyLarge)?.copyWith(
                      color: off
                          ? KRowColors.disabledTitle(scheme, brightness)
                          : (w.titleStyle ?? textTheme.bodyLarge)?.color,
                    ),
                    child: w.title,
                  ),
                  if (w.subtitle != null)
                    DefaultTextStyle.merge(
                      style: textTheme.bodySmall?.copyWith(
                        color: off
                            ? KRowColors.disabledSubtitle(scheme, brightness)
                            : scheme.onSurfaceVariant,
                      ),
                      child: w.subtitle!,
                    ),
                ],
              ),
            ),
            if (w.comingSoon) ...[
              const KGap(KSpace.x3),
              Text(
                w.soonLabel!,
                style: textTheme.labelMedium?.copyWith(
                  color: off
                      ? KRowColors.disabledSubtitle(scheme, brightness)
                      : scheme.onSurfaceVariant,
                ),
              ),
            ] else if (w.trailing != null) ...[
              const KGap(KSpace.x3),
              if (w.sharedTrailing)
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: trailing!,
                  ),
                )
              else
                trailing!,
            ],
          ],
        ),
      ),
    );
    if (off) {
      return MergeSemantics(child: Semantics(enabled: false, child: content));
    }
    final Widget row = w.onTap == null
        ? content
        : Material(
            type: MaterialType.transparency,
            child: InkWell(
              hoverColor: KRowColors.hover(scheme.onSurface),
              focusColor: KRowColors.press(scheme.onSurface),
              highlightColor: KRowColors.press(scheme.onSurface),
              onTap: w.onTap,
              onFocusChange: (v) => setState(() => _focused = v),
              child: KFocusRing(
                focused: _focused,
                radius: SetupRowSlot.ringRadius(context),
                inset: SetupRowSlot.ringInset(context),
                child: content,
              ),
            ),
          );
    if (!pressable) return row;
    final label = w.longPressLabel;
    return Semantics(
      customSemanticsActions: {
        if (label != null && w.onLongPress != null)
          CustomSemanticsAction(label: label): w.onLongPress!,
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: w.onLongPress,
        onSecondaryTap: w.onSecondaryTap,
        child: row,
      ),
    );
  }
}

/// Keeps a long press or a right click on a button inside a [SetupRowFrame]
/// from reaching the row's own actions: the nearest recogniser wins and does
/// nothing.
class RowGestureShield extends StatelessWidget {
  const RowGestureShield({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      GestureDetector(onLongPress: () {}, onSecondaryTap: () {}, child: child);
}
