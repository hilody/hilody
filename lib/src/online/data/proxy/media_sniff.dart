import 'dart:typed_data';

import 'proxy_limits.dart';

/// The answer of [sniffMedia].
sealed class SniffResult {
  const SniffResult();
}

/// The window is not full yet: call again with at least [atLeast] bytes (or
/// the whole body when it is shorter).
final class SniffNeedMore extends SniffResult {
  const SniffNeedMore(this.atLeast);

  final int atLeast;
}

/// A playable container; [format] is `mp3`, `mov` or `matroska`.
final class SniffFormat extends SniffResult {
  const SniffFormat(this.format);

  final String format;
}

/// Not a format the engine is pinned to, or a playlist / text in disguise.
final class SniffRefused extends SniffResult {
  const SniffRefused();
}

const _refused = SniffRefused();

/// The `Content-Type` the proxy sends for a sniffed [format]. Never the
/// upstream's or the plugin's label.
String contentTypeOf(String format) => switch (format) {
  'mp3' => 'audio/mpeg',
  'mov' => 'audio/mp4',
  'matroska' => 'audio/webm',
  _ => 'application/octet-stream',
};

/// Decides what [head] (the first bytes of a body of [total] bytes) is.
///
/// It answers only on a full window: `min(markerScan, total)` bytes, more when
/// an ID3 tag (and the zero padding after it) needs it. A head that already
/// holds the whole body (`head.length >= total`) is final. The playlist
/// marker scan covers every byte of [head], tag bytes included, so a
/// playlist cannot hide behind a valid first frame.
SniffResult sniffMedia(
  Uint8List head, {
  required int total,
  ProxyLimits limits = const ProxyLimits(),
}) {
  final complete = head.length >= total;
  var want = total < limits.markerScan ? total : limits.markerScan;
  if (head.length < want) return SniffNeedMore(want);
  if (hasPlaylistMarker(head)) return _refused;

  var offset = 0;
  if (_startsWith(head, 0x49, 0x44, 0x33)) {
    if (head.length < 10) return complete ? _refused : SniffNeedMore(10);
    final size = _syncsafe(head, 6);
    if (size == null) return _refused;
    final tagEnd = 10 + size + ((head[5] & 0x10) != 0 ? 10 : 0);
    if (tagEnd > limits.maxTagBytes) return _refused;
    offset = tagEnd;
    if (head.length < offset + 4) {
      return complete ? _refused : SniffNeedMore(offset + 4);
    }
    // Zero padding after the tag, bounded.
    final padEnd = offset + _maxPadding;
    while (offset < head.length && offset < padEnd && head[offset] == 0) {
      offset++;
    }
    want = offset + 4;
    if (head.length < want) return complete ? _refused : SniffNeedMore(want);
    return _validFrame(head, offset) ? const SniffFormat('mp3') : _refused;
  }

  if (_validFrame(head, 0)) return const SniffFormat('mp3');
  if (head.length >= 12 && _isFtyp(head, total)) {
    return const SniffFormat('mov');
  }
  if (_startsWith(head, 0x1A, 0x45, 0xDF, 0xA3)) {
    return const SniffFormat('matroska');
  }
  return _refused;
}

const _maxPadding = 64 * 1024;

bool _startsWith(Uint8List b, int a0, int a1, int a2, [int? a3]) =>
    b.length >= (a3 == null ? 3 : 4) &&
    b[0] == a0 &&
    b[1] == a1 &&
    b[2] == a2 &&
    (a3 == null || b[3] == a3);

int? _syncsafe(Uint8List b, int at) {
  var out = 0;
  for (var i = 0; i < 4; i++) {
    final v = b[at + i];
    if (v & 0x80 != 0) return null;
    out = (out << 7) | v;
  }
  return out;
}

/// An MPEG audio frame header at [at]: sync, a real version and layer, a
/// fixed bitrate, a known sample rate. ADTS (layer 0) fails here.
bool _validFrame(Uint8List b, int at) {
  if (b.length < at + 4) return false;
  final b1 = b[at + 1];
  final b2 = b[at + 2];
  if (b[at] != 0xFF || (b1 & 0xE0) != 0xE0) return false;
  if ((b1 & 0x06) == 0 || (b1 & 0x18) == 0x08) return false;
  final bitrate = b2 >> 4;
  if (bitrate == 0 || bitrate == 15) return false;
  return ((b2 >> 2) & 3) != 3;
}

bool _isFtyp(Uint8List b, int total) {
  if (b[4] != 0x66 || b[5] != 0x74 || b[6] != 0x79 || b[7] != 0x70) {
    return false;
  }
  final size = (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
  return size >= 8 && size <= total;
}

/// Whether [head] holds a playlist marker (`#EXTM3U`, `#EXT-X-`, `ffconcat`,
/// `[playlist]`). Also used by the HLS segment check.
bool hasPlaylistMarker(Uint8List head) =>
    _contains(head, _extm3u) ||
    _contains(head, _extX) ||
    _contains(head, _ffconcat) ||
    _contains(head, _playlist, ignoreCase: true);

final _extm3u = '#EXTM3U'.codeUnits;
final _extX = '#EXT-X-'.codeUnits;
final _ffconcat = 'ffconcat'.codeUnits;
final _playlist = '[playlist]'.codeUnits;

int _lower(int c) => c >= 0x41 && c <= 0x5A ? c + 0x20 : c;

/// Whether [needle] (lower case when [ignoreCase]) occurs in [bytes].
bool _contains(Uint8List bytes, List<int> needle, {bool ignoreCase = false}) {
  final last = bytes.length - needle.length;
  for (var i = 0; i <= last; i++) {
    var j = 0;
    while (j < needle.length &&
        (ignoreCase ? _lower(bytes[i + j]) : bytes[i + j]) == needle[j]) {
      j++;
    }
    if (j == needle.length) return true;
  }
  return false;
}
