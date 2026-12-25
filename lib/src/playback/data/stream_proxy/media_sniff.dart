import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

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

/// Formats allowed on the plugin stream route.
const pluginSniffFormats = {'mp3', 'mov', 'matroska', 'flac', 'ogg'};

/// Extended formats allowed on the cloud stream route.
const cloudSniffFormats = {
  'mp3',
  'mov',
  'flac',
  'ogg',
  'wav',
  'aiff',
  'ape',
  'wv',
  'dsf',
  'aac',
};

/// A playable container recognized within the route's allowlist.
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
  'flac' => 'audio/flac',
  'ogg' => 'audio/ogg',
  'wav' => 'audio/wav',
  'aiff' => 'audio/aiff',
  'ape' => 'audio/x-ape',
  'wv' => 'audio/x-wavpack',
  'dsf' => 'audio/x-dsf',
  'aac' => 'audio/aac',
  _ => 'application/octet-stream',
};

/// Decides what [head] (the first bytes of a body of [total] bytes) is.
///
/// It answers only on a full window: `min(markerScan, total)` bytes, more when
/// an ID3 tag (the zero padding or the junk after it too) needs it. A head that already
/// holds the whole body (`head.length >= total`) is final. The playlist
/// marker scan covers every byte of [head], tag bytes included, so a
/// playlist cannot hide behind a valid first frame. Only formats present in
/// [allowed] are accepted; everything else is refused.
///
/// [scan] carries the search over calls on the same growing head.
///
/// [scanPlaylists] false skips that scan, the slow part on a long tag. Only for
/// bytes that passed it before and that the engine opens with a pinned format.
SniffResult sniffMedia(
  Uint8List head, {
  required int total,
  ProxyLimits limits = const ProxyLimits(),
  Set<String> allowed = pluginSniffFormats,
  bool scanPlaylists = true,
  PlaylistScan? scan,
}) {
  final complete = head.length >= total;
  var want = total < limits.markerScan ? total : limits.markerScan;
  if (head.length < want) return SniffNeedMore(want);
  if (scanPlaylists && (scan ?? PlaylistScan()).finds(head)) return _refused;

  SniffResult accept(String format) =>
      allowed.contains(format) ? SniffFormat(format) : _refused;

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
    // Zeros to the end of the head: wait for the whole padding, not for each
    // read of it.
    want = offset == head.length && offset < padEnd ? padEnd + 4 : offset + 4;
    if (head.length < offset + 4) {
      return complete ? _refused : SniffNeedMore(want);
    }
    if (_validFrame(head, offset)) return accept('mp3');
    if (_startsAt(head, offset, 0x66, 0x4C, 0x61, 0x43)) return accept('flac');
    if (_validAdts(head, offset)) return accept('aac');
    // A tag written over the start of the file can state too small a size.
    want = tagEnd + _maxTagJunk + 3 * _maxFrame;
    if (head.length < want && !complete) return SniffNeedMore(want);
    for (var at = tagEnd; at < tagEnd + _maxTagJunk; at++) {
      if (_threeFrames(head, at)) return accept('mp3');
    }
    return _refused;
  }

  final detected = _detectMagic(head, total);
  return detected == null ? _refused : accept(detected);
}

String? _detectMagic(Uint8List head, int total) {
  if (_validFrame(head, 0)) return 'mp3';
  if (head.length >= 12 && _isFtyp(head, total)) return 'mov';
  if (_startsWith(head, 0x1A, 0x45, 0xDF, 0xA3)) return 'matroska';
  if (_startsWith(head, 0x66, 0x4C, 0x61, 0x43)) return 'flac';
  if (_startsWith(head, 0x4F, 0x67, 0x67, 0x53)) return 'ogg';
  if (_isWav(head)) return 'wav';
  if (_isAiff(head)) return 'aiff';
  if (_startsWith(head, 0x4D, 0x41, 0x43, 0x20)) return 'ape';
  if (_startsWith(head, 0x77, 0x76, 0x70, 0x6B)) return 'wv';
  if (_startsWith(head, 0x44, 0x53, 0x44, 0x20)) return 'dsf';
  if (_validAdts(head, 0)) return 'aac';
  return null;
}

const _maxPadding = 64 * 1024;

/// Junk accepted between a tag and the first frame, and the longest layer III
/// frame (320 kbps at 32 kHz, padded).
const _maxTagJunk = 4096;
const _maxFrame = 1441;

const _kbps1 = [
  0,
  32,
  40,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  160,
  192,
  224,
  256,
  320,
];
const _kbps2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];

/// Three layer III frames in a row at [at]: chance bytes do not chain.
bool _threeFrames(Uint8List b, int at) {
  for (var n = 0; n < 3; n++) {
    if (!_validFrame(b, at) || (b[at + 1] & 0x06) != 0x02) return false;
    final version = (b[at + 1] >> 3) & 3;
    final b2 = b[at + 2];
    final rate =
        const [44100, 48000, 32000][(b2 >> 2) & 3] ~/
        (version == 3 ? 1 : (version == 2 ? 2 : 4));
    final kbps = (version == 3 ? _kbps1 : _kbps2)[b2 >> 4];
    at += (version == 3 ? 144000 : 72000) * kbps ~/ rate + ((b2 >> 1) & 1);
  }
  return true;
}

bool _startsWith(Uint8List b, int a0, int a1, int a2, [int? a3]) =>
    _startsAt(b, 0, a0, a1, a2, a3);

bool _startsAt(Uint8List b, int at, int a0, int a1, int a2, [int? a3]) =>
    b.length >= at + (a3 == null ? 3 : 4) &&
    b[at] == a0 &&
    b[at + 1] == a1 &&
    b[at + 2] == a2 &&
    (a3 == null || b[at + 3] == a3);

bool _isWav(Uint8List b) =>
    b.length >= 12 &&
    _startsAt(b, 0, 0x52, 0x49, 0x46, 0x46) &&
    _startsAt(b, 8, 0x57, 0x41, 0x56, 0x45);

bool _isAiff(Uint8List b) =>
    b.length >= 12 &&
    _startsAt(b, 0, 0x46, 0x4F, 0x52, 0x4D) &&
    b[8] == 0x41 &&
    b[9] == 0x49 &&
    b[10] == 0x46 &&
    (b[11] == 0x46 || b[11] == 0x43);

/// An ADTS AAC frame header at [at]: syncword 0xFFF, MPEG-2/4, layer 00,
/// and a defined sampling-frequency index (0..12).
bool _validAdts(Uint8List b, int at) {
  if (b.length < at + 4) return false;
  if (b[at] != 0xFF || (b[at + 1] & 0xF6) != 0xF0) return false;
  return ((b[at + 2] >> 2) & 0x0F) <= 12;
}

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
bool hasPlaylistMarker(Uint8List head) => PlaylistScan().finds(head);

/// The marker search over a head that grows: each call looks only at what is
/// new, so the work stays in proportion to the bytes read. Keep one per head.
class PlaylistScan {
  /// Bytes searched by all instances.
  @visibleForTesting
  static int scannedBytes = 0;

  var _seen = 0;

  /// [head] must start with the bytes of the call before.
  bool finds(Uint8List head) {
    // Back far enough for a marker cut in two by the call before.
    final from = math.max(0, _seen - _playlist.length + 1);
    _seen = head.length;
    scannedBytes += head.length - from;
    for (var i = from; i < head.length; i++) {
      final found = switch (head[i]) {
        0x23 => _at(head, i, _extm3u) || _at(head, i, _extX), // #
        0x66 => _at(head, i, _ffconcat), // f
        0x5B => _at(head, i, _playlist, ignoreCase: true), // [
        _ => false,
      };
      if (found) return true;
    }
    return false;
  }
}

final _extm3u = '#EXTM3U'.codeUnits;
final _extX = '#EXT-X-'.codeUnits;
final _ffconcat = 'ffconcat'.codeUnits;
final _playlist = '[playlist]'.codeUnits;

int _lower(int c) => c >= 0x41 && c <= 0x5A ? c + 0x20 : c;

/// Whether [needle] (lower case when [ignoreCase]) starts at [at].
bool _at(Uint8List b, int at, List<int> needle, {bool ignoreCase = false}) {
  if (at + needle.length > b.length) return false;
  for (var j = 0; j < needle.length; j++) {
    final c = b[at + j];
    if ((ignoreCase ? _lower(c) : c) != needle[j]) return false;
  }
  return true;
}
