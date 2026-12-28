import 'dart:math';
import 'dart:typed_data';

typedef TagRange = ({int start, int length});
typedef RangeChunk = ({int start, Uint8List bytes});

final class TagBudgetExceeded implements Exception {
  const TagBudgetExceeded();
}

/// The layout walkers restart after each read. Request only the first gap
/// and stop before the caller issues more than `requests` requests.
final class TagBudget {
  TagBudget(this.size, this.chunks);
  final int size;
  final List<RangeChunk> chunks;
  static const head = 32768, maximum = 256 * 1024;
  final List<TagRange> pictures = [];
  TagRange? get picture => pictures.isEmpty ? null : pictures.first;
  void addPicture(TagRange range) => pictures.add(range);

  void ensure(
    int offset,
    int length, {
    int readAhead = 0,
    int limit = maximum,
    int requests = 3,
  }) {
    if (offset < 0 || length < 0 || offset + length > size) {
      throw const FormatException();
    }
    final end = offset + length;
    for (final c in chunks) {
      if (offset >= c.start && offset < c.start + c.bytes.length) {
        offset = c.start + c.bytes.length;
      }
    }
    if (offset >= end) return;
    final available = limit - chunks.fold<int>(0, (n, c) => n + c.bytes.length);
    if (chunks.length >= requests || available < end - offset) {
      throw const TagBudgetExceeded();
    }
    throw NeedBytes((
      start: offset,
      length: min(min(size - offset, available), max(end - offset, readAhead)),
    ));
  }

  int byte(int p) {
    for (final c in chunks) {
      if (p >= c.start && p < c.start + c.bytes.length) {
        return c.bytes[p - c.start];
      }
    }
    throw const FormatException();
  }

  int number(int p, int n, {bool sync = false}) {
    var result = 0;
    for (var i = 0; i < n; i++) {
      final v = byte(p + i);
      if (sync && v > 127) throw const FormatException();
      result = (result << (sync ? 7 : 8)) | v;
    }
    return result;
  }

  String code(int p, int n) =>
      String.fromCharCodes(List.generate(n, (i) => byte(p + i)));
}

final class NeedBytes implements Exception {
  const NeedBytes(this.range);
  final TagRange range;
}
