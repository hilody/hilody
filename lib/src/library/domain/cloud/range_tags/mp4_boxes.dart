import 'tag_budget.dart';

void mp4Boxes(TagBudget b) {
  var p = 0;
  while (p + 8 <= b.size) {
    b.ensure(p, 8, readAhead: TagBudget.head);
    final kind = b.code(p + 4, 4);
    var length = b.number(p, 4);
    if (length == 1) {
      b.ensure(p, 16, readAhead: TagBudget.head);
      length = b.number(p + 8, 8);
      if (length < 16) throw const FormatException();
    } else if (length == 0) {
      length = b.size - p;
    }
    if (length < 8 || length > b.size - p) throw const FormatException();
    if (kind == 'moov') {
      b.ensure(p, length);
      return;
    }
    p += length;
  }
  throw const FormatException();
}
