import 'package:flutter/rendering.dart';

/// The scroll offset that stands line [index], the [current] one, low in its
/// view: the furthest built line from whose top to the end of the words of the
/// current one there is no more than [room] stands at the top; when none does,
/// the words end [room] under the top. [tail] is what the current row has under
/// its words.
double lyricsLowOffset({
  required RenderObject current,
  required int index,
  required RenderObject? Function(int index) lineAt,
  required double room,
  required double tail,
}) {
  double topOf(RenderObject line) =>
      RenderAbstractViewport.of(line).getOffsetToReveal(line, 0).offset;
  var first = topOf(current);
  final end = first + (current as RenderBox).size.height - tail;
  // A row that alone is too tall lets what stands over its words, a time or a
  // wider gap, leave at the top.
  if (end - first > room) return end - room;
  for (var i = index - 1; i >= 0; i--) {
    final line = lineAt(i);
    if (line == null) break;
    final top = topOf(line);
    if (end - top > room + 0.5) break;
    first = top;
  }
  return first;
}
