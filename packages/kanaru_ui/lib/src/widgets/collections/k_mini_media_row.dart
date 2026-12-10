import 'package:material_ui/material_ui.dart';

import '../../theme/k_row_colors.dart';
import '../k_cover.dart';
import '../k_equalizer_icon.dart';
import '../media/k_play_mark.dart';
import '../media/k_cover_number_badge.dart';
import '../media/k_playing_overlay.dart';
import 'k_row_number_style.dart';

/// A song row drawn small, as a picture inside a preview card (the number
/// style picker): the look of a [KMediaCard] row at 34 dp, with the same
/// colours. It is a picture, not a control: no tap, no hover, and its text
/// never follows the text scale.
///
/// Draws the number as a badge on the cover or as a column in place of the
/// cover, by [style]. A [current] row shows the playing bars on a veil on the
/// cover, or in the column, and the playing gradient. The bars run, and the
/// texts are read out by screen readers: a caller that shows the row as a
/// still picture excludes it from semantics and sets
/// `MediaQuery.disableAnimations`.
class KMiniMediaRow extends StatelessWidget {
  const KMiniMediaRow({
    super.key,
    required this.title,
    required this.artist,
    required this.time,
    required this.number,
    this.current = false,
    required this.style,
  });

  final String title;
  final String artist;
  final String time;
  final int number;

  /// The row of the song that is playing.
  final bool current;

  /// Where the number goes; the row never follows the app-wide setting.
  final KRowNumberStyle style;

  static const double height = 34;
  static const double radius = 8;
  static const double coverSize = 26;
  static const double coverRadius = 6;
  static const double numberColumnWidth = 20;
  static const double badgeInset = 2;
  static const double badgeSize = 10;
  static const double barsSize = 10;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = current ? KRowColors.playingInk(scheme) : scheme.onSurface;
    final soft = current
        ? ink.withValues(alpha: KRowColors.containerSoftAlpha)
        : scheme.onSurfaceVariant;
    final column = style == KRowNumberStyle.column;

    // Letter spacing stays the theme's (the list rows add none either); line
    // heights split their leading evenly, as CSS does.
    TextStyle text(double size, double line, FontWeight weight, Color color) =>
        theme.textTheme.bodyMedium!.copyWith(
          fontSize: size,
          height: line / size,
          fontWeight: weight,
          color: color,
          leadingDistribution: TextLeadingDistribution.even,
          fontFeatures: const [FontFeature.tabularFigures()],
        );

    Text line(String value, TextStyle style) => Text(
      value,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      textScaler: TextScaler.noScaling,
      style: style,
    );

    final bars = KEqualizerIcon(
      mark: KPlayMark.playing,
      size: barsSize,
      color: ink,
    );
    final Widget lead;
    if (column) {
      lead = SizedBox(
        width: numberColumnWidth,
        child: Center(
          child: current
              ? bars
              : line('$number', text(10, 14, FontWeight.w500, soft)),
        ),
      );
    } else {
      lead = SizedBox.square(
        dimension: coverSize,
        child: Stack(
          children: [
            KCover(
              image: null,
              size: coverSize,
              placeholderSeed: title,
              radius: const BorderRadius.all(Radius.circular(coverRadius)),
            ),
            if (current)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.scrim.withValues(
                      alpha: KPlayingOverlay.scrimAlpha,
                    ),
                    borderRadius: const BorderRadius.all(
                      Radius.circular(coverRadius),
                    ),
                  ),
                  child: Center(
                    child: KEqualizerIcon(
                      mark: KPlayMark.playing,
                      size: barsSize,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            PositionedDirectional(
              end: badgeInset,
              bottom: badgeInset,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.scrim.withValues(
                    alpha: KCoverNumberBadge.scrimAlpha,
                  ),
                  borderRadius: BorderRadius.circular(badgeSize / 2),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: badgeSize,
                    minHeight: badgeSize,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: line(
                        '$number',
                        text(8, 10, FontWeight.w600, Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: current ? null : KRowColors.fill(theme.brightness),
          gradient: current ? KRowColors.playingGradient(scheme) : null,
          borderRadius: const BorderRadius.all(Radius.circular(radius)),
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, end: 6),
          child: Row(
            children: [
              lead,
              SizedBox(width: column ? 4 : 6),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    line(title, text(10, 13, FontWeight.w700, ink)),
                    line(artist, text(9, 12, FontWeight.w400, soft)),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              line(time, text(8, 12, FontWeight.w500, soft)),
            ],
          ),
        ),
      ),
    );
  }
}
