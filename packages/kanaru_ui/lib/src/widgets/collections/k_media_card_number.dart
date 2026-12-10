import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../tokens/k_icon_size.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../k_check_mark.dart';
import '../k_equalizer_icon.dart';
import '../media/k_play_mark.dart';
import '../media/k_cover_number_badge.dart';
import 'k_row_number_style.dart';

/// Ranks that get the emphasised look (`primary` badge, bold `primary`
/// number) in a ranked list.
const int kTopRanks = 3;

/// Whether the number of a row is drawn at all: the list is numbered
/// (`position` not null) and this row has one (more than 0).
bool kHasRowNumber(int? position) => position != null && position > 0;

/// Inset of the cover badge from the cover's bottom-end corner.
const double kCoverBadgeInset = KSpace.x1;

/// Number pill on the bottom-end corner of a cover, to be a child of the
/// cover's `Stack`.
class KMediaCardCoverBadge extends StatelessWidget {
  const KMediaCardCoverBadge({
    super.key,
    required this.number,
    required this.ranked,
  });

  final int number;
  final bool ranked;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    end: kCoverBadgeInset,
    bottom: kCoverBadgeInset,
    child: KCoverNumberBadge(
      number: number,
      top: ranked && number <= kTopRanks,
    ),
  );
}

TextStyle? _numberStyle(BuildContext context, {bool bold = false}) =>
    Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
      fontWeight: bold ? FontWeight.w700 : null,
    );

/// Width of the number column: at least [minWidth], and wide enough for the
/// widest number of the list ([widest], in tabular digits at the current text
/// scale) plus [KSpace.x1] on each side, so every row of the list lines up.
double kMediaCardNumberColumnWidth(
  BuildContext context, {
  required int widest,
  required double minWidth,
}) {
  final digits = widest < 1 ? 1 : widest.toString().length;
  final painter = TextPainter(
    text: TextSpan(
      text: '9' * digits,
      style: _numberStyle(context, bold: true),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return math.max(minWidth, width.ceilToDouble() + 2 * KSpace.x1);
}

/// The check mark of a selected card in the number column's spot (24 dp,
/// centred), drawn outside the dim of an unavailable row.
class KMediaCardNumberMark extends StatelessWidget {
  const KMediaCardNumberMark({
    super.key,
    required this.width,
    required this.height,
  });

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: const Center(
      child: KCheckMark(size: _markSize, state: KCheckState.on),
    ),
  );
}

const double _markSize = 24;

/// The number column of a numbered row in [KRowNumberStyle.column]. First
/// match wins: the selection mark (selecting or selected), the equalizer or
/// play glyph of the current row, the number, nothing (a row without a
/// number). The number is read as "n." before the title, also while the mark
/// covers it.
class KMediaCardNumberColumn extends StatelessWidget {
  const KMediaCardNumberColumn({
    super.key,
    required this.position,
    required this.width,
    required this.height,
    required this.ranked,
    required this.current,
    required this.mark,
    required this.selecting,
    required this.selected,
    required this.hidden,
    required this.color,
    required this.ink,
  });

  final int position;
  final double width;

  /// The row's content height (as tall as a cover), so a row without a cover
  /// block is as tall as one with it.
  final double height;
  final bool ranked;
  final bool current;
  final KPlayMark mark;
  final bool selecting;
  final bool selected;

  /// Draws nothing (the mark of a dimmed, selected row is drawn outside the
  /// dim).
  final bool hidden;

  /// Number colour (the row's soft ink).
  final Color color;

  /// Equalizer colour (the row's ink).
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final instant = MediaQuery.disableAnimationsOf(context);
    final top = ranked && position > 0 && position <= kTopRanks;
    final Widget child;
    if (hidden) {
      child = const SizedBox.shrink(key: ValueKey('empty'));
    } else if (selecting || selected) {
      child = KCheckMark(
        key: const ValueKey('mark'),
        size: _markSize,
        state: selected ? KCheckState.on : KCheckState.off,
      );
    } else if (current) {
      child = KEqualizerIcon(
        key: const ValueKey('playing'),
        mark: mark,
        size: KIconSize.sm,
        color: ink,
      );
    } else if (position > 0) {
      child = Text(
        '$position',
        key: const ValueKey('number'),
        maxLines: 1,
        softWrap: false,
        style: _numberStyle(
          context,
          bold: top,
        )?.copyWith(color: top ? Theme.of(context).colorScheme.primary : color),
      );
    } else {
      child = const SizedBox.shrink(key: ValueKey('empty'));
    }
    return SizedBox(
      width: width,
      height: height,
      child: Center(
        child: Semantics(
          label: position > 0 ? '$position.' : null,
          child: ExcludeSemantics(
            child: AnimatedSwitcher(
              duration: instant ? Duration.zero : KMotion.fast,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
