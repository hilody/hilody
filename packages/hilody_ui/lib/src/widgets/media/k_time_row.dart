import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../layout/drawn_text_style.dart';
import '../../tokens/k_shape.dart';
import '../k_press_dim.dart';

/// The one-line row under the seek band: [start] (elapsed), [details]
/// (format) centred in what is left, [end] (total).
///
/// The two times are never cut. [details] lists candidates from the longest
/// to the shortest; the first that fits the space left is drawn, else the last
/// one, ellipsized. The full first candidate is the accessible text whichever
/// is drawn. The row is as high with an empty [details] as with a format.
///
/// With [onDetails] the whole middle (between the two times, [tail] taller
/// than the row) is one button; the times do not react.
class KTimeRow extends StatefulWidget {
  const KTimeRow({
    super.key,
    this.start,
    this.end,
    this.details = const [],
    this.detailsColor,
    this.onDetails,
    this.detailsActionLabel = '',
    this.tail = 0,
  });

  /// The two times; without them (both null) the row is the details alone,
  /// at its start.
  final Widget? start;
  final Widget? end;

  /// Candidate texts, longest first. Empty: nothing between the times.
  final List<String> details;

  /// Colour of the details when not the row's own (a failure).
  final Color? detailsColor;

  /// Tap on the middle. Active only while [details] is not empty.
  final VoidCallback? onDetails;

  /// Spoken after the first candidate: what the tap does.
  final String detailsActionLabel;

  /// Height under the row that belongs to the tap area. Always reserved, so
  /// the layout is the same with and without a format or a tap.
  final double tail;

  /// Smallest width of each time slot.
  static const double minTimeWidth = 32;

  /// Gap between a time and the details.
  static const double gap = 12;

  /// Line height at 100 % text, whatever the theme's `labelSmall` says.
  static const double _lineHeight = 16;

  /// Style of the whole row: `labelSmall` in `onSurfaceVariant`, tabular
  /// figures.
  static TextStyle styleOf(BuildContext context) {
    final theme = Theme.of(context);
    final base = theme.textTheme.labelSmall ?? const TextStyle();
    final size = base.fontSize ?? 11;
    return base.copyWith(
      fontSize: size,
      height: _lineHeight / size,
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Height of the row at the current text scale (16 dp at 100 %, 32 at
  /// 200 %). Layouts reserve this much.
  static double heightFor(BuildContext context) {
    final style = styleOf(context);
    return MediaQuery.textScalerOf(context).scale(style.fontSize!) *
        style.height!;
  }

  @override
  State<KTimeRow> createState() => _KTimeRowState();
}

class _KTimeRowState extends State<KTimeRow> {
  // Measuring runs only when one of these changes, not on every rebuild.
  List<String>? _keyDetails;
  double? _keyWidth;
  TextStyle? _keyStyle;
  TextScaler? _keyScaler;
  TextDirection? _keyDirection;
  Locale? _keyLocale;
  String _chosen = '';

  String _choose(
    double maxWidth,
    TextStyle style,
    TextScaler scaler,
    TextDirection direction,
    Locale? locale,
  ) {
    if (_keyWidth == maxWidth &&
        _keyStyle == style &&
        _keyScaler == scaler &&
        _keyDirection == direction &&
        _keyLocale == locale &&
        listEquals(_keyDetails, widget.details)) {
      return _chosen;
    }
    var chosen = widget.details.isEmpty ? '' : widget.details.last;
    for (final candidate in widget.details) {
      final painter = TextPainter(
        text: TextSpan(text: candidate, style: style),
        textDirection: direction,
        textScaler: scaler,
        locale: locale,
        maxLines: 1,
      );
      try {
        painter.layout();
        if (painter.width <= maxWidth) {
          chosen = candidate;
          break;
        }
      } finally {
        painter.dispose();
      }
    }
    _keyWidth = maxWidth;
    _keyStyle = style;
    _keyScaler = scaler;
    _keyDirection = direction;
    _keyLocale = locale;
    _keyDetails = List.of(widget.details);
    return _chosen = chosen;
  }

  @override
  Widget build(BuildContext context) {
    final style = KTimeRow.styleOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final details = widget.details;
    final onDetails = details.isEmpty ? null : widget.onDetails;
    final rowHeight = KTimeRow.heightFor(context);
    Widget time(Widget child, {AlignmentGeometry? align}) => SizedBox(
      height: rowHeight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: KTimeRow.minTimeWidth),
        child: Align(
          alignment: align ?? AlignmentDirectional.centerStart,
          widthFactor: 1,
          child: child,
        ),
      ),
    );
    return SizedBox(
      height: rowHeight + widget.tail,
      child: DefaultTextStyle.merge(
        style: style,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.start case final start?) ...[
              time(start),
              const SizedBox(width: KTimeRow.gap),
            ],
            Expanded(
              child: details.isEmpty
                  ? const SizedBox.shrink()
                  : LayoutBuilder(
                      builder: (context, box) {
                        final text = _choose(
                          box.maxWidth,
                          drawnTextStyle(context, style),
                          scaler,
                          direction,
                          locale,
                        );
                        final line = Align(
                          alignment: widget.start == null
                              ? AlignmentDirectional.topStart
                              : Alignment.topCenter,
                          child: SizedBox(
                            height: rowHeight,
                            child: Align(
                              alignment: widget.start == null
                                  ? AlignmentDirectional.centerStart
                                  : Alignment.center,
                              child: Text(
                                text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                                style: widget.detailsColor == null
                                    ? style
                                    : style.copyWith(
                                        color: widget.detailsColor,
                                      ),
                              ),
                            ),
                          ),
                        );
                        if (onDetails == null) {
                          return Semantics(
                            label: details.first,
                            excludeSemantics: true,
                            child: line,
                          );
                        }
                        return KPressDim(
                          onPressed: onDetails,
                          radius: KRadius.xxs,
                          semanticLabel:
                              '${details.first} ${widget.detailsActionLabel}'
                                  .trim(),
                          child: line,
                        );
                      },
                    ),
            ),
            if (widget.end case final end?) ...[
              const SizedBox(width: KTimeRow.gap),
              time(end, align: AlignmentDirectional.centerEnd),
            ],
          ],
        ),
      ),
    );
  }
}
