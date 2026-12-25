import 'package:material_ui/material_ui.dart';

/// One line that is cut at its start, so the end of a long host name (the
/// part that names the site) stays.
class KTailText extends StatelessWidget {
  const KTailText(this.value, {super.key, this.style});

  final String value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        bool fits(String text) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width <= box.maxWidth;
        }

        var shown = value;
        if (!fits(shown)) {
          var low = 1;
          var high = value.length;
          while (low < high) {
            final mid = (low + high) ~/ 2;
            if (fits('…${value.substring(mid)}')) {
              high = mid;
            } else {
              low = mid + 1;
            }
          }
          shown = '…${value.substring(low)}';
        }
        return Text(shown, style: style, maxLines: 1, softWrap: false);
      },
    );
  }
}
