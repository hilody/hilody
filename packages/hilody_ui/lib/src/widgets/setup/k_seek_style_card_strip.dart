import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_check_mark.dart';
import '../k_press_surface.dart';
import 'dashed_outline.dart';
import 'k_seek_style_card_parts.dart';

/// Width over height of the picture of a tile.
const double seekStyleTileAspect = 5 / 2;

/// Gap between a tile's picture and its name.
const double _nameGap = 6;

const double _markSize = 20;

double _line(BuildContext context, TextStyle style) =>
    (MediaQuery.textScalerOf(context).scale(style.fontSize!) *
            (style.height ?? 1))
        .ceilToDouble();

TextStyle _nameStyle(BuildContext context, {required bool selected}) =>
    Theme.of(context).textTheme.bodyMedium!
        .copyWith(fontWeight: selected ? FontWeight.w700 : FontWeight.w600);

double _markHeight(BuildContext context) =>
    math.max(_markSize, _line(context, Theme.of(context).textTheme.bodySmall!));

/// Height of a tile under its picture: two name lines and the mark line are
/// always reserved, so nothing moves when the choice or a state does.
double seekStyleTileBelow(BuildContext context) =>
    _nameGap +
    2 * _line(context, _nameStyle(context, selected: true)) +
    _markHeight(context);

/// The mark under a card or tile: the check mark and, beside it, the state.
class SeekStyleMarkLine extends StatelessWidget {
  const SeekStyleMarkLine({
    super.key,
    required this.selected,
    this.status,
    this.unreadable = false,
  });

  final bool selected;
  final String? status;
  final bool unreadable;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox(
        height: _markHeight(context),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            KCheckMark(
              state: selected ? KCheckState.on : KCheckState.off,
              size: _markSize,
            ),
            if (status case final text?) ...[
              const SizedBox(width: KSpace.x1),
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall!.copyWith(
                    color: unreadable ? scheme.error : scheme.primary,
                    fontWeight: unreadable ? FontWeight.w400 : FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The body of a [KSeekStyleCardLook.tile] card.
class SeekStyleTile extends StatelessWidget {
  const SeekStyleTile({
    super.key,
    required this.preview,
    required this.title,
    required this.status,
    required this.selected,
    required this.fallback,
    required this.unreadable,
    required this.overlay,
    required this.ring,
  });

  final Widget preview;
  final String title;
  final String? status;
  final bool selected;
  final bool fallback;
  final bool unreadable;

  /// Hover / press tint of the picture.
  final double overlay;

  /// Puts the focus ring round the picture.
  final Widget Function(Widget child) ring;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = _nameStyle(context, selected: selected);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ring(
          AspectRatio(
            aspectRatio: seekStyleTileAspect,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: ShapeDecoration(
                color: scheme.onSurface.withValues(alpha: overlay),
                shape: RoundedRectangleBorder(
                  borderRadius: KRadius.lg,
                  side: BorderSide(
                    color: selected
                        ? scheme.primary
                        : unreadable
                        ? scheme.error.withValues(alpha: 0.55)
                        : scheme.outlineVariant,
                    width: selected || unreadable ? 2 : 1,
                  ),
                ),
              ),
              child: ClipRRect(
                borderRadius: KRadius.lg,
                child: ColoredBox(
                  color: unreadable ? scheme.errorContainer : scheme.surface,
                  child: ExcludeSemantics(
                    child: Center(
                      child: unreadable
                          ? Icon(
                              KIcons.errorCircle,
                              size: KIconSize.lg,
                              color: scheme.onErrorContainer,
                            )
                          : preview,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: _nameGap),
        // Room for two name lines is kept under the mark, so a row is one
        // height whatever the names.
        SizedBox(
          height: seekStyleTileBelow(context) - _nameGap,
          child: Column(
            children: [
              ExcludeSemantics(
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (fallback)
                        const WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: SeekStyleFallbackStar(),
                        ),
                      TextSpan(text: title),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: style,
                  strutStyle: StrutStyle.fromTextStyle(
                    style,
                    forceStrutHeight: true,
                  ),
                ),
              ),
              SeekStyleMarkLine(
                selected: selected,
                status: status,
                unreadable: unreadable,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The dashed "Add" tile of a row or grid of tiles.
class SeekStyleAddTile extends StatelessWidget {
  const SeekStyleAddTile({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = onTap != null
        ? scheme.onSurfaceVariant
        : scheme.onSurface.withValues(alpha: 0.38);
    return KPressSurface(
      onPressed: onTap,
      radius: KRadius.lg,
      semanticLabel: semanticLabel,
      builder: (context, overlay, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: seekStyleTileAspect,
            child: DashedOutline(
              color: scheme.outlineVariant,
              radius: KRadius.lg.topLeft.x,
              strokeWidth: 2,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(alpha: overlay),
                  borderRadius: KRadius.lg,
                ),
                child: Center(
                  child: Icon(KIcons.add, size: KIconSize.lg, color: ink),
                ),
              ),
            ),
          ),
          const SizedBox(height: _nameGap),
          SizedBox(
            height: seekStyleTileBelow(context) - _nameGap,
            child: ExcludeSemantics(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: _nameStyle(
                  context,
                  selected: false,
                ).copyWith(color: ink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
