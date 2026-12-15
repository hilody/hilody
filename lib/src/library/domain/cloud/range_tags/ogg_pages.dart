import 'head_tail_fallback.dart';
import 'tag_budget.dart';

/// Follow continuation pages through the comment packet, then include the
/// final granule position for the duration.
void oggPages(TagBudget b) {
  var p = 0, packets = 0;
  while (packets < 2) {
    b.ensure(p, 27, readAhead: TagBudget.head);
    if (b.code(p, 4) != 'OggS') throw const FormatException();
    final segments = b.byte(p + 26);
    p += 27;
    b.ensure(p, segments, readAhead: TagBudget.head);
    var payload = 0;
    for (var i = 0; i < segments && packets < 2; i++) {
      final n = b.byte(p + i);
      payload += n;
      if (n < 255) packets++;
    }
    p += segments;
    b.ensure(p, payload, readAhead: TagBudget.head);
    p += payload;
  }
  headTailFallback(b);
}
