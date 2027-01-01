import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../pro_badge.dart';
import '../k_skeleton_line.dart';
import 'k_optional_slots.dart';

/// Text sizes and line heights of a media card, shared by the text column and
/// the card's height maths ([KMediaCard.extentOf]).
abstract final class KMediaCardMetrics {
  static const double titleSize = 15;
  static const double lineSize = 13;
  static const double lineHeight = 1.35;

  /// Icon size of a mark before the third line.
  static const double markIconSize = 14;

  /// Title style of a media card (also used by the mini player).
  static TextStyle? titleStyle(TextTheme t) => t.bodyLarge?.copyWith(
    fontWeight: FontWeight.w600,
    fontSize: titleSize,
    height: lineHeight,
  );

  /// Style of the lines under the title.
  static TextStyle? lineStyle(TextTheme t) =>
      t.bodySmall?.copyWith(fontSize: lineSize, height: lineHeight);

  /// Height of one text line of [size] under [scaler].
  static double line(TextScaler scaler, double size) =>
      scaler.scale(size) * lineHeight;

  /// Height of the three reserved lines (title + two lines).
  static double textBlock(TextScaler scaler) =>
      line(scaler, titleSize) + 2 * line(scaler, lineSize);
}

/// Text column of a media card: title (with an optional tag), then two lines.
/// Always three lines high so every card of a list has the same height.
class KMediaCardText extends StatelessWidget {
  const KMediaCardText({
    super.key,
    required this.title,
    required this.ink,
    required this.soft,
    this.titleLabel,
    this.titleLines = 1,
    this.titleWraps = false,
    this.line3Splits = false,
    this.line2,
    this.line3,
    this.line3Leading,
    this.loading = false,
    this.barColor,
    this.line3Color,
    this.line3Strong = false,
  });

  final String title;
  final String? titleLabel;
  final int titleLines;

  /// See [KMediaCard.titleWraps].
  final bool titleWraps;

  /// See [KMediaCard.line3Splits].
  final bool line3Splits;

  final String? line2;
  final String? line3;

  /// A small mark before [line3], then " · ". It may draw at zero size: the
  /// line then looks as it does without it. Never takes a tap or focus.
  final Widget? line3Leading;

  /// Draw placeholder bars instead of text (same line heights).
  final bool loading;

  /// Colour of the placeholder bars.
  final Color? barColor;

  /// Colour of the title.
  final Color ink;

  /// Colour of the lines under the title.
  final Color soft;

  /// Colour of [line3] when it differs from [soft] (the missing-file error).
  final Color? line3Color;

  /// See [KMediaCard.line3Strong].
  final bool line3Strong;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);

    Widget line(String? text, double size, TextStyle? base, Color color) {
      return SizedBox(
        height: KMediaCardMetrics.line(scaler, size),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          child: Text(
            text ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: base?.copyWith(color: color),
          ),
        ),
      );
    }

    Widget marked(Widget mark, TextStyle? base) {
      final style = base?.copyWith(
        color: line3Color ?? soft,
        fontWeight: line3Strong ? FontWeight.w700 : null,
      );
      Text text(String value) => Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
      final rest = line3 == null || line3!.isEmpty ? null : line3;
      return SizedBox(
        height: KMediaCardMetrics.line(scaler, KMediaCardMetrics.lineSize),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          child: KLeadingLine(
            leading: DefaultTextStyle.merge(
              style: base?.copyWith(color: soft),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: IconTheme.merge(
                data: IconThemeData(
                  size: KMediaCardMetrics.markIconSize,
                  color: soft,
                ),
                child: IgnorePointer(child: ExcludeFocus(child: mark)),
              ),
            ),
            separator: rest == null ? null : text(' · '),
            text: rest == null ? null : text(rest),
          ),
        ),
      );
    }

    Widget bar(double size, double fraction) => KSkeletonLine(
      fontSize: size,
      widthFactor: fraction,
      lineHeight: KMediaCardMetrics.lineHeight,
      color: barColor ?? ink.withValues(alpha: 0.12),
    );

    if (loading) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bar(KMediaCardMetrics.titleSize, 0.6),
          bar(KMediaCardMetrics.lineSize, 0.4),
          SizedBox(
            height: KMediaCardMetrics.line(scaler, KMediaCardMetrics.lineSize),
          ),
        ],
      );
    }

    final lineStyle = KMediaCardMetrics.lineStyle(textTheme);
    final titleStyle = KMediaCardMetrics.titleStyle(textTheme);
    if (titleWraps && titleLines == 1 && line3 == null) {
      return LayoutBuilder(
        builder: (context, box) {
          final painter = TextPainter(
            text: TextSpan(
              text: title,
              style: DefaultTextStyle.of(context).style.merge(titleStyle),
            ),
            maxLines: 1,
            textScaler: scaler,
            textDirection: Directionality.of(context),
          )..layout(maxWidth: box.maxWidth);
          final short = painter.didExceedMaxLines;
          painter.dispose();
          // The second line moves down to the third, so nothing is lost and
          // the card keeps its height.
          return KMediaCardText(
            title: title,
            titleLabel: titleLabel,
            titleLines: short ? 2 : 1,
            line2: short ? null : line2,
            line3: short ? line2 : null,
            line3Leading: line3Leading,
            barColor: barColor,
            ink: ink,
            soft: soft,
            line3Color: line3Color,
            line3Strong: line3Strong,
          );
        },
      );
    }
    final split = line3?.indexOf(' · ') ?? -1;
    if (line3Splits &&
        split > 0 &&
        titleLines == 1 &&
        line3Leading == null &&
        scaler.scale(KMediaCardMetrics.lineSize) > KMediaCardMetrics.lineSize) {
      return LayoutBuilder(
        builder: (context, box) {
          final painter = TextPainter(
            text: TextSpan(
              text: line3,
              style: DefaultTextStyle.of(context).style.merge(lineStyle),
            ),
            maxLines: 1,
            textScaler: scaler,
            textDirection: Directionality.of(context),
          )..layout(maxWidth: box.maxWidth);
          final short = painter.didExceedMaxLines && box.maxWidth < 0;
          painter.dispose();
          return KMediaCardText(
            title: title,
            titleLabel: titleLabel,
            line2: short ? line3!.substring(0, split) : line2,
            line3: short ? line3!.substring(split + 3) : line3,
            barColor: barColor,
            ink: ink,
            soft: soft,
            line3Color: line3Color,
            line3Strong: line3Strong,
          );
        },
      );
    }
    // A two-line title takes the room of a title and a second line.
    final twoLineHeight =
        KMediaCardMetrics.line(scaler, KMediaCardMetrics.titleSize) +
        KMediaCardMetrics.line(scaler, KMediaCardMetrics.lineSize);

    final titleRow = Row(
      children: [
        Flexible(
          child: titleLines == 2
              ? SizedBox(
                  height: twoLineHeight,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle?.copyWith(
                        fontSize: KMediaCardMetrics.titleSize,
                        color: ink,
                        height:
                            twoLineHeight /
                            (2 * scaler.scale(KMediaCardMetrics.titleSize)),
                      ),
                    ),
                  ),
                )
              : line(title, KMediaCardMetrics.titleSize, titleStyle, ink),
        ),
        if (titleLabel != null) ...[
          const KGap(KSpace.x2),
          ProBadge(label: titleLabel!),
        ],
      ],
    );
    // A row of one line only (no second or third line) centres its title on
    // the height of a full three-line block, like the cover beside it.
    if (titleLines != 2 &&
        line2 == null &&
        line3 == null &&
        line3Leading == null) {
      return SizedBox(
        height:
            KMediaCardMetrics.line(scaler, KMediaCardMetrics.titleSize) +
            2 * KMediaCardMetrics.line(scaler, KMediaCardMetrics.lineSize),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: titleRow,
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        titleRow,
        if (titleLines != 2)
          line(line2, KMediaCardMetrics.lineSize, lineStyle, soft),
        if (line3Leading == null)
          line(
            line3,
            KMediaCardMetrics.lineSize,
            line3Strong
                ? lineStyle?.copyWith(fontWeight: FontWeight.w700)
                : lineStyle,
            line3Color ?? soft,
          )
        else
          marked(line3Leading!, lineStyle),
      ],
    );
  }
}
