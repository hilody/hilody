import 'dart:typed_data';

import 'flat_refusal.dart';

/// One ISO-BMFF box: [start] is the offset of its size field in the buffer.
class Mp4Box {
  const Mp4Box(this.type, this.start, this.headerSize, this.size);

  final String type;
  final int start;
  final int headerSize;
  final int size;

  int get end => start + size;
  int get payloadStart => start + headerSize;
}

const _invalid = FlatRefusal(FlatRefusalKind.invalid);

/// Boxes per walk: a real container holds a few dozen; the cap keeps a
/// hostile run of 8-byte boxes from becoming hundreds of thousands of objects.
const defaultMaxBoxes = 4096;

/// Reads the boxes laid end to end in `bytes[from, to)`. The cursor strictly
/// increases (every box is at least 8 bytes) and the boxes must fill the range
/// exactly. Size 0 (to the end), a size under 8 or a 64-bit size that is under
/// 16 or longer than what is left (checked before any addition; a value of
/// 2^63 or more reads negative) throw [FlatRefusal] `invalid`.
List<Mp4Box> readBoxes(
  Uint8List bytes,
  int from,
  int to, {
  int maxBoxes = defaultMaxBoxes,
}) {
  if (from < 0 || to > bytes.length || from > to) throw _invalid;
  final data = ByteData.sublistView(bytes);
  final out = <Mp4Box>[];
  var pos = from;
  while (pos < to) {
    if (out.length >= maxBoxes) throw _invalid;
    final left = to - pos;
    if (left < 8) throw _invalid;
    var size = data.getUint32(pos);
    var header = 8;
    if (size == 1) {
      if (left < 16) throw _invalid;
      size = data.getUint64(pos + 8);
      header = 16;
      if (size < 16) throw _invalid;
    } else if (size < 8) {
      throw _invalid;
    }
    if (size > left) throw _invalid;
    out.add(
      Mp4Box(String.fromCharCodes(bytes, pos + 4, pos + 8), pos, header, size),
    );
    pos += size;
  }
  return out;
}

/// The child boxes of [box] (a container: no fields before the children).
List<Mp4Box> childrenOf(Uint8List bytes, Mp4Box box, {int skip = 0}) {
  needPayload(box, skip);
  return readBoxes(bytes, box.payloadStart + skip, box.end);
}

/// Refuses a box whose payload is shorter than [n] bytes, so fixed-offset
/// reads never reach the next sibling.
void needPayload(Mp4Box b, int n) {
  if (b.size - b.headerSize < n) throw _invalid;
}

/// The single child of [type] among [boxes], null when absent, `invalid` when
/// there are several.
Mp4Box? only(List<Mp4Box> boxes, String type) {
  Mp4Box? found;
  for (final b in boxes) {
    if (b.type != type) continue;
    if (found != null) throw _invalid;
    found = b;
  }
  return found;
}

/// Like [only] but the box must exist.
Mp4Box need(List<Mp4Box> boxes, String type) =>
    only(boxes, type) ?? (throw _invalid);

/// Big-endian reads that refuse (not throw RangeError) past the buffer end.
extension Mp4Reader on Uint8List {
  int u8(int at) => at >= 0 && at < length ? this[at] : throw _invalid;

  int u16(int at) => at >= 0 && at + 2 <= length
      ? ByteData.sublistView(this).getUint16(at)
      : throw _invalid;

  int u32(int at) => at >= 0 && at + 4 <= length
      ? ByteData.sublistView(this).getUint32(at)
      : throw _invalid;

  /// 64-bit; a value of 2^63 or more reads negative: callers refuse it.
  int u64(int at) => at >= 0 && at + 8 <= length
      ? ByteData.sublistView(this).getUint64(at)
      : throw _invalid;
}
