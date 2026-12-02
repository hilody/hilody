import 'dart:typed_data';

import 'flat_refusal.dart';
import 'mp4_boxes.dart';

const _invalid = FlatRefusal(FlatRefusalKind.invalid);
const _unsupported = FlatRefusal(FlatRefusalKind.unsupportedCodec);

const _rates = [
  96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, //
  16000, 12000, 11025, 8000, 7350,
];
const _channelsOf = [0, 1, 2, 3, 4, 5, 6, 8];
const _allowedAot = {1, 2, 3, 4, 5, 29};

/// `objectTypeIndication` values that carry AAC: 0x40 (MPEG-4 audio) and
/// 0x66 / 0x67 / 0x68 (MPEG-2 AAC Main / LC / SSR). The AudioSpecificConfig
/// still has to pass [_allowedAot]. SSR (AOT 3) stays allowed: its frames are
/// 1 024 samples and its raw data block is bounded like LC's, so the slot size
/// of `FlatLayout.slotSize` still holds. 0x69 / 0x6b (MPEG-1/2 audio, MP3)
/// and everything else are refused.
const _aacOti = {0x40, 0x66, 0x67, 0x68};

/// What the `esds` of an `mp4a` entry says about the stream.
class AacConfig {
  const AacConfig({
    required this.aot,
    required this.rate,
    required this.channels,
    required this.sbrRate,
  });

  final int aot;
  final int rate;
  final int channels;

  /// The SBR extension rate, 0 when the stream has none.
  final int sbrRate;
}

/// Parses an `esds` box (payload after the box header): OTI must be `0x40`
/// or `0x66` to `0x68` (AAC), the AudioSpecificConfig must be a plain AAC family with a fixed
/// channel configuration 1 to 7 and rates in 8 000 to 96 000.
AacConfig parseEsds(Uint8List b, Mp4Box esds) {
  needPayload(esds, 4);
  var p = esds.payloadStart + 4; // version + flags
  final end = esds.end;
  final es = _descriptor(b, p, end, 0x03);
  p = es.body + 2; // ES_ID
  final flags = b.u8(p++);
  if (flags & 0x80 != 0) p += 2;
  if (flags & 0x40 != 0) p += 1 + b.u8(p);
  if (flags & 0x20 != 0) p += 2;
  final dec = _descriptor(b, p, es.end, 0x04);
  if (!_aacOti.contains(b.u8(dec.body))) throw _unsupported;
  final info = _descriptor(b, dec.body + 13, dec.end, 0x05);
  return _parseAsc(b, info.body, info.end);
}

class _Desc {
  const _Desc(this.body, this.end);
  final int body;
  final int end;
}

_Desc _descriptor(Uint8List b, int at, int limit, int tag) {
  if (at >= limit || b.u8(at) != tag) throw _invalid;
  var p = at + 1;
  var len = 0;
  for (var i = 0; i < 4; i++) {
    final v = b.u8(p++);
    len = (len << 7) | (v & 0x7f);
    if (v & 0x80 == 0) break;
  }
  if (p + len > limit) throw _invalid;
  return _Desc(p, p + len);
}

class _Bits {
  _Bits(this.b, int start, this.endByte) : pos = start * 8;
  final Uint8List b;
  final int endByte;
  int pos;

  int get left => endByte * 8 - pos;

  int read(int n) {
    if (n > left) throw _invalid;
    var v = 0;
    for (var i = 0; i < n; i++, pos++) {
      v = (v << 1) | ((b[pos >> 3] >> (7 - (pos & 7))) & 1);
    }
    return v;
  }

  int rate() {
    final i = read(4);
    if (i == 15) return read(24);
    if (i >= _rates.length) throw _invalid;
    return _rates[i];
  }
}

AacConfig _parseAsc(Uint8List b, int start, int end) {
  final r = _Bits(b, start, end);
  var aot = r.read(5);
  if (aot == 31) aot = 32 + r.read(6);
  if (!_allowedAot.contains(aot)) throw _unsupported;
  final rate = r.rate();
  final config = r.read(4);
  if (config < 1 || config > 7) throw _unsupported;
  var sbr = 0;
  if (aot == 5 || aot == 29) {
    sbr = r.rate();
    // The underlying object type follows; GASpecificConfig is not needed.
    final inner = r.read(5);
    if (inner == 31) r.read(6);
  } else {
    r.read(1); // frameLengthFlag
    if (r.read(1) == 1) r.read(14); // dependsOnCoreCoder + delay
    // extensionFlag, then extensionFlag3 for the object types allowed here.
    if (r.read(1) == 1) r.read(1);
    // Backward-compatible explicit SBR signalling (sync extension 0x2b7).
    if (r.left >= 16 && r.read(11) == 0x2b7 && r.read(5) == 5) {
      if (r.read(1) == 1) sbr = r.rate();
    }
  }
  for (final x in [rate, if (sbr != 0) sbr]) {
    if (x < 8000 || x > 96000) throw _unsupported;
  }
  return AacConfig(
    aot: aot,
    rate: rate,
    channels: _channelsOf[config],
    sbrRate: sbr,
  );
}
