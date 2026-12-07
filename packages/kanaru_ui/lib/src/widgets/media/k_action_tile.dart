import 'package:material_ui/material_ui.dart';

import '../../tokens/k_icon_size.dart';
import '../../tokens/k_shape.dart';
import '../k_press_surface.dart';
import 'k_action_tile_row.dart';

/// One tile of the button row under the controls of Now Playing: 56 high,
/// radius 16, `surfaceContainerHigh`, and the whole tile is one button.
///
/// The glyph ([icon], or [glyph] for a drawing of its own such as a
/// [KDotIcon]) is 24 dp. Under it, [captionGap] below, sits a one-line
/// [caption] in `labelSmall`, centred. Whether captions show is not the tile's
/// decision: inside a [KActionTileRow] all tiles show them or none does; a
/// tile outside a row always shows its caption. With no caption the glyph is
/// centred in the same 56.
///
/// [active] draws glyph and caption in `primary`; [held] in
/// `onSurfaceVariant` at 70 % (a paused count); a null [onPressed] is
/// disabled, glyph and caption dimmed to 38 %, and the [tooltip] still explains
/// why. The tile's own background never fades. Semantics: one button named
/// [semanticLabel] (else [tooltip]); the caption adds nothing to it.
class KActionTile extends StatelessWidget {
  const KActionTile({
    super.key,
    this.icon,
    this.glyph,
    this.caption,
    this.active = false,
    this.held = false,
    required this.tooltip,
    this.semanticLabel,
    required this.onPressed,
    this.focusNode,
  }) : assert(
         (icon == null) != (glyph == null),
         'give exactly one of icon and glyph',
       );

  /// Height of every tile.
  static const double height = 56;

  /// Size of the glyph.
  static const double glyphSize = KIconSize.md;

  /// Space between the glyph and the caption.
  static const double captionGap = 4;

  /// Room a caption keeps free at each side (and above and below it), so it
  /// never touches the edge of the tile.
  static const double captionAir = 2;

  /// Style of every caption before its colour: `labelSmall` with tabular
  /// figures, so a ticking value does not change width. [KActionTileRow]
  /// measures with the same style.
  static TextStyle captionStyle(BuildContext context) =>
      (Theme.of(context).textTheme.labelSmall ?? const TextStyle()).copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// A plain icon, drawn at 24 dp in the tile's colour.
  final IconData? icon;

  /// A drawing of its own, 24 dp square, that sets its own colours.
  final Widget? glyph;

  /// Short text under the glyph; null leaves the tile glyph-only.
  final String? caption;
  final bool active;
  final bool held;
  final String tooltip;
  final String? semanticLabel;

  /// Null disables the tile.
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final Color accent;
    if (!enabled) {
      accent = scheme.onSurface.withValues(alpha: 0.38);
    } else if (held) {
      accent = scheme.onSurfaceVariant.withValues(alpha: 0.7);
    } else if (active) {
      accent = scheme.primary;
    } else {
      accent = scheme.onSurfaceVariant;
    }
    final text = caption;
    final showCaption = text != null && KActionTileRow.captionsShown(context);
    final mark = SizedBox.square(
      dimension: glyphSize,
      child: glyph ?? Icon(icon, size: glyphSize, color: accent),
    );
    // A disabled tile dims its own glyph too; a custom glyph keeps its colours.
    final content = ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          mark,
          if (showCaption) ...[
            const SizedBox(height: captionGap),
            Text(
              text,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
              style: captionStyle(context).copyWith(color: accent),
            ),
          ],
        ],
      ),
    );

    Widget tile(double overlay) => SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: Color.alphaBlend(
            scheme.onSurface.withValues(alpha: overlay),
            scheme.surfaceContainerHigh,
          ),
          shape: KShape.of(KRadius.md),
        ),
        child: Center(child: content),
      ),
    );

    return KPressSurface(
      onPressed: onPressed,
      radius: KRadius.md,
      semanticLabel: semanticLabel ?? tooltip,
      focusNode: focusNode,
      builder: (context, overlay, _) => Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: tile(overlay),
      ),
    );
  }
}
