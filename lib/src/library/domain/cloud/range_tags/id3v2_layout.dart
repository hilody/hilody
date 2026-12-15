import 'dart:math';

import 'tag_budget.dart';

void id3v2Layout(TagBudget b) {
  if (b.size < 10 || b.code(0, 3) != 'ID3') {
    final length = min(b.size, 128);
    b.ensure(b.size - length, length);
    final footer = b.size - 32;
    if (footer >= 0 && b.code(footer, 8) == 'APETAGEX') {
      var size = 0;
      for (var i = 3; i >= 0; i--) {
        size = (size << 8) | b.byte(footer + 12 + i);
      }
      if (size < 32 || size > b.size) throw const FormatException();
      if (size > length) b.ensure(b.size - size, size - length);
    }
    return;
  }
  final version = b.byte(3);
  final end = 10 + b.number(6, 4, sync: true);
  if (end > b.size || version < 3 || version > 4) throw const FormatException();
  var p = 10;
  if (b.byte(5) & 64 != 0) {
    b.ensure(p, 4);
    final ext = b.number(p, 4, sync: version == 4) + (version == 3 ? 4 : 0);
    b.ensure(p, ext);
    p += ext;
  }
  while (p + 10 <= end) {
    b.ensure(p, 10, readAhead: TagBudget.head);
    if (b.byte(p) == 0) break;
    final length = b.number(p + 4, 4, sync: version == 4);
    if (p + 10 + length > end) throw const FormatException();
    if (b.code(p, 4) == 'APIC') {
      b.picture ??= (start: p + 10, length: length);
    } else {
      b.ensure(p + 10, length, readAhead: TagBudget.head);
    }
    p += 10 + length;
  }
  // Include the first audio frame for Xing and VBRI.
  b.ensure(end, min(b.size - end, 4096));
}
