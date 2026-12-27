import 'package:material_ui/material_ui.dart';

import '../tokens/k_icon_size.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_press_surface.dart';

/// Padding between the track edge and its segments.
const double kSegmentedTrackPad = KSpace.x1 / 2;

/// M3 disabled content opacity.
const double _kDisabledOpacity = 0.38;

/// The width each segment needs for one line: its label, the room of what
/// stands before it and the segment's own padding.
List<double> kSegmentedWidths(
  BuildContext context,
  List<(String, double)> labels,
) {
  final base = Theme.of(context).textTheme.labelLarge;
  final scaler = MediaQuery.textScalerOf(context);
  final dir = Directionality.of(context);
  return [
    for (final (label, lead) in labels)
      () {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            // The chosen weight is the widest one.
            style: base?.copyWith(fontWeight: FontWeight.w700),
          ),
          textDirection: dir,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final needed = painter.width.ceilToDouble() + lead + 2 * KSpace.x2;
        painter.dispose();
        return needed;
      }(),
  ];
}

/// Whether every label fits on one line in an equal share of [width].
/// Internal to `KSegmented`; not exported.
bool kSegmentedLabelsFit(
  BuildContext context,
  List<String> labels,
  double width,
) {
  final base = Theme.of(context).textTheme.labelLarge;
  final scaler = MediaQuery.textScalerOf(context);
  final dir = Directionality.of(context);
  final share = (width - 2 * kSegmentedTrackPad) / labels.length;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        // The chosen weight is the widest one.
        style: base?.copyWith(fontWeight: FontWeight.w700),
      ),
      textDirection: dir,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final needed = painter.width + 2 * KSpace.x2;
    painter.dispose();
    if (needed > share) return false;
  }
  return true;
}

/// One segment face of a `KSegmented`. Internal; not exported.
class KSegmentedPart extends StatelessWidget {
  const KSegmentedPart({
    super.key,
    required this.label,
    required this.selected,
    required this.focusNode,
    this.leading,
    this.icon,
    this.selectedIcon,
    this.icons,
    required this.onTap,
    required this.minHeight,
    required this.radius,
    this.facePad = 0,
  });

  final String label;
  final bool selected;
  final FocusNode focusNode;

  /// Decoration before the label, excluded from semantics.
  final Widget? leading;

  /// Icon-only segment: [icon], or [selectedIcon] while chosen, in place of
  /// the label text; [label] becomes the tooltip.
  final IconData? icon;
  final IconData? selectedIcon;
  final List<IconData>? icons;

  /// Null: the segment is disabled.
  final VoidCallback? onTap;
  final double minHeight;
  final BorderRadius radius;

  /// Tappable room above and below the painted face.
  final double facePad;

  /// The label (wraps up to 3 lines at large text scales, never ellipsizes),
  /// with the [leading] picture before it when there is one.
  Widget _labelRow(BuildContext context, Color fg) {
    final text = Text(
      label,
      maxLines: 3,
      softWrap: true,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: fg,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
    final lead = leading;
    if (lead == null) return text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ExcludeSemantics(child: lead),
        const SizedBox(width: KSpace.x1 + 2),
        Flexible(child: text),
      ],
    );
  }

  Widget _padded(Widget face) => facePad == 0
      ? face
      : Padding(
          padding: EdgeInsets.symmetric(vertical: facePad),
          child: face,
        );

  bool get _iconOnly => icon != null || icons != null;

  /// The icon, filled while chosen, or the row of [icons], shrunk to fit a
  /// narrow segment.
  Widget _iconFace(Color fg) => switch (icons) {
    null => Icon(selected ? selectedIcon : icon, color: fg),
    final all => FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        // Buttons keep their order in right-to-left, like transport controls.
        textDirection: TextDirection.ltr,
        children: [for (final i in all) Icon(i, color: fg, size: KIconSize.sm)],
      ),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.fast;
    final face = KPressSurface(
      onPressed: onTap,
      radius: radius,
      semanticLabel: label,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      focusNode: focusNode,
      builder: (context, overlay, _) => _padded(
        AnimatedContainer(
          duration: duration,
          curve: KMotion.emphasized,
          decoration: ShapeDecoration(
            color: Color.alphaBlend(
              scheme.onSurface.withValues(alpha: overlay),
              selected ? scheme.secondaryContainer : const Color(0x00000000),
            ),
            shape: KShape.of(radius),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.x2,
            vertical: KSpace.x1 / 2,
          ),
          // heightFactor 1: no stretching to the track's room; the minimum
          // height centres the label.
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight - KSpace.x1),
            child: Center(
              heightFactor: 1,
              child: _iconOnly ? _iconFace(fg) : _labelRow(context, fg),
            ),
          ),
        ),
      ),
    );
    final shown = onTap == null
        ? Opacity(opacity: _kDisabledOpacity, child: face)
        : face;
    // Icon-only: the whole segment is the tooltip target. It stays out of
    // semantics: the segment already speaks [label].
    return !_iconOnly
        ? shown
        : Tooltip(message: label, excludeFromSemantics: true, child: shown);
  }
}
