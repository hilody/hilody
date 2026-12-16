import 'package:material_ui/material_ui.dart';

/// One line of [text] that, when it does not fit, loses its **start** and
/// shows "…" there, so the end (the nearest parent folder) always stays
/// visible. The cut is computed here from the real width and text scale;
/// callers hand over the whole path. Works in both text directions: the
/// start is the logical start, the line is aligned to the directional start.
class KFolderHeaderPath extends StatelessWidget {
  const KFolderHeaderPath({super.key, required this.text, required this.style});

  final String text;
  final TextStyle style;

  static const String _ellipsis = '…';

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final shown = _fit(text, base, direction, scaler, constraints.maxWidth);
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            shown,
            style: style,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
          ),
        );
      },
    );
  }

  static String _fit(
    String text,
    TextStyle style,
    TextDirection direction,
    TextScaler scaler,
    double maxWidth,
  ) {
    bool fits(String s) {
      final painter = TextPainter(
        text: TextSpan(text: s, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width <= maxWidth;
    }

    if (!maxWidth.isFinite || fits(text)) return text;
    // Smallest cut start whose suffix (with the ellipsis) still fits.
    var lo = 1;
    var hi = text.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (fits('$_ellipsis${text.substring(_safeStart(text, mid))}')) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return '$_ellipsis${text.substring(_safeStart(text, lo))}';
  }

  /// Moves [i] forward so a cut never splits a surrogate pair or leaves a
  /// combining mark without its base letter.
  static int _safeStart(String text, int i) {
    var at = i;
    while (at < text.length) {
      final unit = text.codeUnitAt(at);
      final isLowSurrogate = unit >= 0xDC00 && unit <= 0xDFFF;
      final isCombining = unit >= 0x0300 && unit <= 0x036F;
      if (!isLowSurrogate && !isCombining) break;
      at++;
    }
    return at;
  }
}
