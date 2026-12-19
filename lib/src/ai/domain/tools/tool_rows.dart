import 'dart:convert';

import '../text/text_sanitizer.dart';
import 'tool_env.dart';

/// Largest tool result the model gets, in UTF-8 bytes.
const int toolResultMaxBytes = 16 * 1024;

/// Most characters of one cell; longer text is cut with an ellipsis.
const int _cellMaxRunes = 200;

/// One cell of a row. Text comes from tags or the model's own earlier turns,
/// so it is untrusted: control, bidi and zero-width characters are removed,
/// then `\`, `|`, CR and LF are escaped so a cell can never end itself or
/// start a new row.
String escapeCell(String? value) {
  if (value == null) return '';
  var text = sanitizeText(value, keepLineBreaks: true);
  if (text.runes.length > _cellMaxRunes) {
    text = '${clipRunes(text, _cellMaxRunes - 1)}…';
  }
  return text
      .replaceAll(r'\', r'\\')
      .replaceAll('|', r'\|')
      .replaceAll('\r', r'\r')
      .replaceAll('\n', r'\n');
}

/// `a|b|c` from escaped cells; a null cell is empty.
String joinRow(Iterable<Object?> cells) =>
    cells.map((c) => c == null ? '' : escapeCell('$c')).join('|');

/// `id|title|artist|album|year`.
String trackRowText(TrackRow t) =>
    joinRow([t.id, t.title, t.artist, t.album, t.year]);

/// `entryId|trackId|title|artist|album|year`, or `entryId||(unavailable)` when
/// [t] is null so an unavailable song's id is never sent.
String queueEntryRow(QueueEntryRef e, TrackRow? t) => t == null
    ? joinRow([e.entryId, null, '(unavailable)'])
    : joinRow([e.entryId, e.trackId, t.title, t.artist, t.album, t.year]);

/// Tools whose result rows name songs, with the column of the song (track)
/// id in each row. Other leading columns are rank or entry ids, which are
/// not track ids. The tool descriptions state the same layouts; a result of
/// a tool not listed here never makes a song id known.
const Map<String, int> songRowIdColumn = {
  'search_library': 0,
  'get_track_info': 0,
  'get_now_playing': 0,
  'get_playlist_tracks': 1,
  'get_queue': 1,
  'get_listening_stats': 1,
  // Its result has no rows, only a top-level `trackId`.
  'get_lyrics': 0,
  'search_source': 0,
  'browse_source': 0,
};

/// The cell at [column] of a row written by [joinRow] as a song id, or null
/// when the row is too short, the cell is empty or not a plain integer.
/// Splits on `|` that is not escaped, so a `\|` inside a title never moves
/// the column.
int? trackIdOfRow(String row, int column) {
  var index = 0;
  final cell = StringBuffer();
  for (var i = 0; i < row.length; i++) {
    final ch = row[i];
    if (ch == r'\' && i + 1 < row.length) {
      if (index == column) cell.write(row.substring(i, i + 2));
      i++;
    } else if (ch == '|') {
      if (index == column) break;
      index++;
    } else if (index == column) {
      cell.write(ch);
    }
  }
  if (index != column) return null;
  final text = cell.toString();
  return RegExp(r'^\d{1,18}$').hasMatch(text) ? int.parse(text) : null;
}

/// A list result: [rows] (already formatted, never cut), the [total] of the
/// whole list and the [offset] of its first row. When the encoded result
/// would pass [maxBytes], only the first rows that fit are kept and the
/// result says `"truncated": true` with the `nextOffset` to ask for next.
/// [head] adds fixed fields (they come first and always stay). [spans] says
/// how many input positions each row stands for (a row can follow ids that
/// have no row): the next page starts after the spans of the kept rows.
/// Without it every row is one position.
String listResult({
  required List<String> rows,
  required int total,
  required int offset,
  Map<String, Object?> head = const {},
  List<int>? spans,
  int maxBytes = toolResultMaxBytes,
}) {
  assert(spans == null || spans.length == rows.length);
  int consumed(int n) =>
      spans == null ? n : spans.take(n).fold(0, (a, b) => a + b);

  String encode(int n) => jsonEncode({
    ...head,
    'total': total,
    'offset': offset,
    'items': rows.sublist(0, n),
    if (n < rows.length) 'truncated': true,
    if (n < rows.length) 'nextOffset': offset + consumed(n),
  });

  var n = rows.length;
  if (utf8.encode(encode(n)).length <= maxBytes) return encode(n);
  // Binary search for the most rows that fit; at least one so the model can
  // always move on.
  var low = 1;
  var high = n - 1;
  while (low < high) {
    final mid = (low + high + 1) >> 1;
    if (utf8.encode(encode(mid)).length <= maxBytes) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  n = rows.isEmpty ? 0 : low;
  return encode(n);
}
