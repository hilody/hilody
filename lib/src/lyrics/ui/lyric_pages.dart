import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// A sung line cut into pages: how many rows it takes whole, and the
/// `[from, to)` slice of its text that each page shows.
typedef LyricPages = ({int rows, List<({int from, int to})> pages});

/// Cuts [line] into pages of at most [maxRows] rows at [width]. A line that
/// fits is one page, as it is; else the rows are shared evenly between the
/// pages, earlier ones taking the odd row, and every cut falls where the text
/// wraps. The spaces at a cut belong to no page.
LyricPages lyricPages(
  BuildContext context,
  KRubyText line, {
  required double width,
  required int maxRows,
}) {
  final painter = line.painter(context, maxWidth: width);
  final rows = painter.computeLineMetrics().length;
  final whole = (from: 0, to: line.text.length);
  if (rows <= maxRows) {
    painter.dispose();
    return (rows: rows, pages: [whole]);
  }
  final starts = <int>[0];
  final length = painter.plainText.length;
  for (var offset = 0; offset < length;) {
    final row = painter.getLineBoundary(TextPosition(offset: offset));
    if (row.start > starts.last) starts.add(row.start);
    // The space or line break a row ends at is in no row.
    offset = row.end > offset ? row.end : offset + 1;
  }
  painter.dispose();
  final count = (starts.length / maxRows).ceil();
  final cuts = <int>[0];
  var row = 0;
  for (var page = 0; page < count - 1; page++) {
    row += starts.length ~/ count + (page < starts.length % count ? 1 : 0);
    cuts.add(line.textOffset(starts[row]));
  }
  cuts.add(line.text.length);
  return (
    rows: rows,
    pages: [
      for (var i = 0; i < count; i++) _trimmed(line.text, cuts[i], cuts[i + 1]),
    ],
  );
}

({int from, int to}) _trimmed(String text, int from, int to) {
  final slice = text.substring(from, to);
  final start = from + slice.length - slice.trimLeft().length;
  return (from: start, to: from + slice.trimRight().length);
}
