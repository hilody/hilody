import 'tag_budget.dart';

void mp4Boxes(TagBudget b) {
  var p = 0;
  while (b.size - p >= 8) {
    b.ensure(p, 8, readAhead: TagBudget.head);
    final kind = b.code(p + 4, 4);
    var header = 8;
    var length = b.number(p, 4);
    if (length == 1) {
      b.ensure(p, 16, readAhead: TagBudget.head);
      header = 16;
      length = b.number(p + 8, 8);
      if (length < 16) throw const FormatException();
    } else if (length == 0) {
      length = b.size - p;
    }
    if (length < header || length > b.size - p) throw const FormatException();
    if (kind == 'moov') {
      const moovLimit = 4 * 1024 * 1024;
      if (length > moovLimit) throw const TagBudgetExceeded();
      // Include the initial head and optional box-header read outside moov.
      b.ensure(p, length, limit: moovLimit + 2 * TagBudget.head);
      _recordMp4Cover(b, p + header, p + length);
      return;
    }
    p += length;
  }
  throw const FormatException();
}

/// Locates `moov/udta/meta/ilst/covr` within already-fetched bytes so M4A
/// compilation folders detect differing embedded covers with zero extra reads.
void _recordMp4Cover(TagBudget b, int start, int end) {
  final udta = _findChildBox(b, start, end, 'udta');
  if (udta == null) return;
  final meta = _findChildBox(b, udta.bodyStart, udta.end, 'meta');
  if (meta == null || meta.end - meta.bodyStart < 4) return;
  // `meta` is a FullBox with 4 bytes of version + flags before its children.
  final ilst = _findChildBox(b, meta.bodyStart + 4, meta.end, 'ilst');
  if (ilst == null) return;
  final covr = _findChildBox(b, ilst.bodyStart, ilst.end, 'covr');
  if (covr == null || covr.end <= covr.bodyStart) return;
  b.addPicture((start: covr.bodyStart, length: covr.end - covr.bodyStart));
}

({int bodyStart, int end})? _findChildBox(
  TagBudget b,
  int start,
  int end,
  String target,
) {
  var p = start;
  while (end - p >= 8) {
    final rawLen = b.number(p, 4);
    final kind = b.code(p + 4, 4);
    var header = 8;
    var length = rawLen;
    if (rawLen == 1) {
      if (end - p < 16) return null;
      header = 16;
      length = b.number(p + 8, 8);
    } else if (rawLen == 0) {
      length = end - p;
    }
    if (length < header || length > end - p) return null;
    if (kind == target) {
      return (bodyStart: p + header, end: p + length);
    }
    p += length;
  }
  return null;
}
