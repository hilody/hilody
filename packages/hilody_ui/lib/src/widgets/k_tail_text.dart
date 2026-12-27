import 'package:material_ui/material_ui.dart';

import '../layout/drawn_text_style.dart';

/// One line that is cut at its start, so the end of a long host name (the
/// part that names the site) stays.
class KTailText extends StatelessWidget {
  const KTailText(this.value, {super.key, this.style, this.lead = ''});

  final String value;
  final TextStyle? style;

  /// Stays in front of the cut.
  final String lead;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Measured as [Text] will draw it, the system bold text included.
    final drawn = drawnTextStyle(
      context,
      DefaultTextStyle.of(context).style.merge(style),
    );
    return LayoutBuilder(
      builder: (context, box) {
        bool fits(String text) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: drawn),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width <= box.maxWidth;
        }

        var shown = '$lead$value';
        if (!fits(shown)) {
          var low = 1;
          var high = value.length;
          while (low < high) {
            final mid = (low + high) ~/ 2;
            if (fits('$lead…${value.substring(mid)}')) {
              high = mid;
            } else {
              low = mid + 1;
            }
          }
          shown = '$lead…${value.substring(low)}';
        }
        return Text(shown, style: style, maxLines: 1, softWrap: false);
      },
    );
  }
}
