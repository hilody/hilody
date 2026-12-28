import 'dart:math';

import 'tag_budget.dart';

void id3v2Layout(TagBudget b) {
  if (b.size < 10 || b.code(0, 3) != 'ID3') {
    _tail(b, lastFrame: !_hasVbrHeader(b, 0));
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
      b.addPicture((start: p + 10, length: length));
    } else {
      b.ensure(p + 10, length, readAhead: TagBudget.head);
    }
    p += 10 + length;
  }
  // Include the first audio frame for Xing and VBRI.
  b.ensure(end, min(b.size - end, 4096));
  if (_hasVbrHeader(b, end)) return;
  try {
    _tail(b, lastFrame: true);
  } on TagBudgetExceeded {
    // An APEv2 tag too long to fetch: the ID3v2 tag is still good.
  } on FormatException {
    // A broken APEv2 footer: the same.
  }
}

/// Holds any MPEG frame (at most 1729 bytes) before an ID3v1 tag.
const _frameWindow = 4096;

/// Whether the first frame at [from] states the frame count. Without it the
/// decoder measures up to the last frame it finds, so the end must be fetched.
/// The checks are those of lofty's `VbrHeader::read`.
bool _hasVbrHeader(TagBudget b, int from) {
  final limit = min(b.size, from + 4096);
  for (var p = from; p + 4 <= limit; p++) {
    if (b.byte(p) != 0xFF) continue;
    final h = b.byte(p + 1), rates = b.byte(p + 2);
    final version = (h >> 3) & 3, bitrate = rates >> 4;
    if (h < 0xE0 ||
        version == 1 ||
        (h >> 1) & 3 == 0 ||
        bitrate == 0 ||
        bitrate == 15 ||
        (rates >> 2) & 3 == 3) {
      continue;
    }
    final mono = b.byte(p + 3) >> 6 == 3;
    final at = p + 4 + (version == 3 ? (mono ? 17 : 32) : (mono ? 9 : 17));
    if (at + 18 > limit) return false;
    return switch (b.code(at, 4)) {
      'Xing' || 'Info' =>
        b.byte(at + 7) & 3 == 3 &&
            b.number(at + 8, 4) > 0 &&
            b.number(at + 12, 4) > 0,
      'VBRI' => b.number(at + 10, 4) > 0 && b.number(at + 14, 4) > 0,
      _ => false,
    };
  }
  return false;
}

/// The end of the file: ID3v1, an APEv2 tag and, with [lastFrame], the audio
/// frame before them.
// shortcut: more than 4 KiB of other data after the audio (padding, a long
// Lyrics3 tag) still gives a short length; walk back further if seen.
void _tail(TagBudget b, {required bool lastFrame}) {
  // One request more than the head, the tag and the first frame may need.
  void fetch(int from, int to) => b.ensure(
    from,
    to - from,
    requests: 5,
    limit: TagBudget.maximum + 2 * _frameWindow,
  );
  // 160: an ID3v1 tag and the APEv2 footer before it.
  final start = max(0, b.size - (lastFrame ? _frameWindow : 160));
  fetch(start, b.size);
  var end = b.size;
  if (end >= 128 && b.code(end - 128, 3) == 'TAG') end -= 128;
  final footer = end - 32;
  if (footer < 0 || b.code(footer, 8) != 'APETAGEX') return;
  var size = 0;
  for (var i = 3; i >= 0; i--) {
    size = (size << 8) | b.byte(footer + 12 + i);
  }
  if (size < 32 || size > end) throw const FormatException();
  var from = end - size;
  if (lastFrame) {
    // Bit 31 of the flags: a 32 byte header the size does not count.
    if (b.byte(footer + 23) & 0x80 != 0) from -= 32;
    from = max(0, from - _frameWindow);
  }
  if (from < start) fetch(from, start);
}
