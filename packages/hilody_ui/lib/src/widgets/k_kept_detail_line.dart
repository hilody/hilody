import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../layout/drawn_text_style.dart';
import 'k_tail_text.dart';

/// One line of a name and a detail after it: a long name is cut first, the
/// detail stays readable.
class KKeptDetailLine extends StatelessWidget {
  const KKeptDetailLine(
    this.name, {
    super.key,
    this.detail,
    this.keepDetailEnd = false,
  });

  /// Share of the line a long name leaves to the detail. A short name leaves
  /// all the rest.
  static const double _detailShare = 0.6;

  final String name;
  final String? detail;

  /// Cuts the detail at its start, as a host name, not at its end.
  final bool keepDetailEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleSmall;
    final detailStyle = style?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w400,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: name, style: drawnTextStyle(context, style!)),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final nameWidth = painter.width.ceilToDouble();
        painter.dispose();
        return Row(
          children: [
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            if (detail case final detail?)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.max(
                    box.maxWidth * _detailShare,
                    box.maxWidth - nameWidth,
                  ),
                ),
                child: keepDetailEnd
                    ? KTailText(detail, lead: ' · ', style: detailStyle)
                    : Text(
                        ' · $detail',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: detailStyle,
                      ),
              ),
          ],
        );
      },
    );
  }
}
