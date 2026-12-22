import 'package:material_ui/material_ui.dart';

/// Packs selected track titles into one line, keeping the first titles visible.
/// The [fits] callback measures the complete candidate including its `+N`.
String packTitles(List<String> titles, int total, bool Function(String) fits) {
  if (titles.isEmpty || total <= 0) return '';
  final available = titles.take(total).toList();
  final abbreviated = available.map(_abbreviateTitle).toList();

  String candidate(int count, List<String> names) {
    final suffix = total > count ? ' +${total - count}' : '';
    return '${names.take(count).join(', ')}$suffix';
  }

  var count = 0;
  for (var n = abbreviated.length; n > 0; n--) {
    if (fits(candidate(n, abbreviated))) {
      count = n;
      break;
    }
  }
  if (count == 0) {
    final suffix = total > 1 ? ' +${total - 1}' : '';
    // By character: a cut inside an emoji or an accent would show as a box.
    final base = available.first.characters;
    for (var length = base.length; length > 0; length--) {
      final prefix = base.take(length).toString().trimRight();
      if (fits('$prefix…$suffix')) return '$prefix…$suffix';
    }
    if (fits('…$suffix')) return '…$suffix';
    return suffix.trimLeft();
  }

  final names = abbreviated.sublist(0, count);
  for (var i = 0; i < count; i++) {
    final full = available[i];
    if (full == names[i]) continue;
    final trial = [...names]..[i] = full;
    if (fits(candidate(count, trial))) names[i] = full;
  }
  return candidate(count, names);
}

String _abbreviateTitle(String title) {
  final words = title.trim().split(RegExp(r'\s+'));
  if (title.trim().isEmpty || words.length <= 3) return title.trim();
  return '${words.take(3).join(' ')}…';
}

/// The song titles of a selection on one line, packed to its width. Silent for
/// screen readers: the title above already gives the count.
class KPackedTitles extends StatelessWidget {
  const KPackedTitles({
    super.key,
    required this.titles,
    required this.total,
    required this.style,
  });

  final List<String> titles;
  final int total;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      );
      var merged = DefaultTextStyle.of(context).style.merge(style);
      if (MediaQuery.boldTextOf(context)) {
        merged = merged.copyWith(fontWeight: FontWeight.bold);
      }
      final text = packTitles(titles, total, (value) {
        painter
          ..text = TextSpan(text: value, style: merged)
          ..layout();
        return painter.width <= constraints.maxWidth;
      });
      painter.dispose();
      return ExcludeSemantics(
        child: Text(text, maxLines: 1, softWrap: false, style: style),
      );
    },
  );
}
