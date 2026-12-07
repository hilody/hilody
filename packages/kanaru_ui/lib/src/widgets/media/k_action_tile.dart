import 'package:material_ui/material_ui.dart';

import '../../layout/large_text.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_press_surface.dart';

/// One tile of the button row under the controls of Now Playing: 52 high,
/// radius 16, `surfaceContainerHigh`, and the whole tile is one button.
///
/// The glyph ([icon], or [glyph] for a drawing of its own such as a progress
/// ring) is 24 dp and centred. A short [label] sits beside it only when the
/// tile is at least [minLabelWidth] wide, the text is below 200 %, and the
/// glyph, the gap and [widestLabel] fit the tile with [labelInset] free on each side, so the label never squeezes
/// the glyph. The room is kept for [widestLabel] (the widest text the label
/// will show in this run, [label] when null), so a ticking label neither
/// flickers in and out nor moves the glyph.
///
/// [active] draws glyph and label in `primary`; [held] in `onSurfaceVariant`
/// at 70 % (a paused count); a null [onPressed] is disabled and dimmed, and the
/// [tooltip] still explains why. Semantics: one button named [semanticLabel]
/// (else [tooltip]).
class KActionTile extends StatefulWidget {
  const KActionTile({
    super.key,
    this.icon,
    this.glyph,
    this.label,
    this.widestLabel,
    this.active = false,
    this.held = false,
    required this.tooltip,
    this.semanticLabel,
    required this.onPressed,
    this.focusNode,
  }) : assert(
         (icon == null) != (glyph == null),
         'give exactly one of icon and glyph',
       ),
       assert(label != null || widestLabel == null, 'widestLabel needs label');

  /// Height of every tile.
  static const double height = 52;

  /// Narrowest tile that shows its label.
  static const double minLabelWidth = 72;

  /// Size of the glyph and its gap to the label.
  static const double glyphSize = KIconSize.md;
  static const double labelGap = 6;

  /// Room kept free at each side of the tile around glyph and label, so they
  /// never touch its edges.
  static const double labelInset = KSpace.x1 / 2;

  /// A plain icon, drawn at 24 dp in the tile's colour.
  final IconData? icon;

  /// A drawing of its own, 24 dp square, that sets its own colours.
  final Widget? glyph;

  /// Short text beside the glyph; null leaves the tile icon-only.
  final String? label;

  /// The widest text [label] takes while this tile runs.
  final String? widestLabel;
  final bool active;
  final bool held;
  final String tooltip;
  final String? semanticLabel;

  /// Null disables the tile.
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  State<KActionTile> createState() => _KActionTileState();
}

class _KActionTileState extends State<KActionTile> {
  // Measuring runs only when one of these changes, not on every tick.
  String? _keyText;
  TextStyle? _keyStyle;
  TextScaler? _keyScaler;
  TextDirection? _keyDirection;
  Locale? _keyLocale;
  double _labelWidth = 0;

  /// Width of [text] drawn in [style] (cached by what it depends on).
  double _measure(
    String text,
    TextStyle style,
    TextScaler scaler,
    TextDirection direction,
    Locale? locale,
  ) {
    if (_keyText == text &&
        _keyStyle == style &&
        _keyScaler == scaler &&
        _keyDirection == direction &&
        _keyLocale == locale) {
      return _labelWidth;
    }
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      maxLines: 1,
    );
    try {
      painter.layout();
      _labelWidth = painter.width;
    } finally {
      painter.dispose();
    }
    _keyText = text;
    _keyStyle = style;
    _keyScaler = scaler;
    _keyDirection = direction;
    _keyLocale = locale;
    return _labelWidth;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = widget.onPressed != null;
    final Color accent;
    if (!enabled) {
      accent = scheme.onSurface.withValues(alpha: 0.38);
    } else if (widget.held) {
      accent = scheme.onSurfaceVariant.withValues(alpha: 0.7);
    } else if (widget.active) {
      accent = scheme.primary;
    } else {
      accent = scheme.onSurfaceVariant;
    }
    final style = (Theme.of(context).textTheme.labelMedium ?? const TextStyle())
        .copyWith(
          color: accent,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final large = isLargeText(context);
    final label = widget.label;
    final widest = widget.widestLabel ?? label;

    Widget tile(double overlay) => SizedBox(
      height: KActionTile.height,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: Color.alphaBlend(
            scheme.onSurface.withValues(alpha: overlay),
            scheme.surfaceContainerHigh,
          ),
          shape: KShape.of(KRadius.md),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            var showLabel = false;
            var labelWidth = 0.0;
            if (label != null &&
                !large &&
                box.maxWidth >= KActionTile.minLabelWidth) {
              labelWidth = _measure(widest!, style, scaler, direction, locale);
              showLabel =
                  KActionTile.glyphSize + KActionTile.labelGap + labelWidth <=
                  box.maxWidth - 2 * KActionTile.labelInset;
            }
            final glyph = SizedBox.square(
              dimension: KActionTile.glyphSize,
              child:
                  widget.glyph ??
                  Icon(widget.icon, size: KActionTile.glyphSize, color: accent),
            );
            return Center(
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    glyph,
                    if (showLabel) ...[
                      const SizedBox(width: KActionTile.labelGap),
                      SizedBox(
                        width: labelWidth,
                        child: Text(
                          label!,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );

    return KPressSurface(
      onPressed: widget.onPressed,
      radius: KRadius.md,
      semanticLabel: widget.semanticLabel ?? widget.tooltip,
      focusNode: widget.focusNode,
      builder: (context, overlay, _) => Tooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        child: tile(overlay),
      ),
    );
  }
}
