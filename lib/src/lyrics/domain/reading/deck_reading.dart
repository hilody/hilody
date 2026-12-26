import '../../../text/domain/line_reading.dart';

/// What of [reading] stands on the Now Playing deck. Where there is not room
/// for all, a line with a translation ([translating]) gives that the room: a
/// [low] row drops the ruby, large text ([big]) drops the reading altogether,
/// and a low dialog box ([dialog]) drops the reading line too.
LineReading? deckReading(
  LineReading? reading, {
  required bool translating,
  required bool low,
  required bool big,
  bool dialog = false,
}) {
  if (reading == null || !translating || !(low || big)) return reading;
  final bare = big || dialog;
  return LineReading(
    displayText: reading.displayText,
    text: bare ? null : reading.text,
    segments: bare ? const [] : reading.segments,
  );
}
