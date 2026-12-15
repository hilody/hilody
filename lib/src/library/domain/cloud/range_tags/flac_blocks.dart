import 'tag_budget.dart';

void flacBlocks(TagBudget b) {
  if (b.size < 4 || b.code(0, 4) != 'fLaC') throw const FormatException();
  var p = 4;
  while (true) {
    b.ensure(p, 4, readAhead: TagBudget.head);
    final flags = b.byte(p), type = flags & 127, length = b.number(p + 1, 3);
    p += 4;
    if (p + length > b.size) throw const FormatException();
    if (type == 6) {
      b.picture ??= (start: p, length: length);
    } else if (type == 0 || type == 4) {
      b.ensure(p, length, readAhead: TagBudget.head);
    }
    p += length;
    if (flags & 128 != 0) return;
  }
}
