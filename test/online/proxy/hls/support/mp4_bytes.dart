import 'dart:typed_data';

/// Byte helpers, AudioSpecificConfig and silent AAC-LC frames for the
/// synthetic fMP4 builders (no binary fixtures).

Uint8List u32(int v) => (Uint8List(4)..buffer.asByteData().setUint32(0, v));
Uint8List u16(int v) => (Uint8List(2)..buffer.asByteData().setUint16(0, v));
Uint8List u64(int v) => (Uint8List(8)..buffer.asByteData().setUint64(0, v));

Uint8List cat(Iterable<List<int>> parts) =>
    Uint8List.fromList([for (final p in parts) ...p]);

Uint8List box(String type, [List<int> payload = const []]) =>
    cat([u32(8 + payload.length), type.codeUnits, payload]);

/// A box whose size field is written as given (guard tests).
Uint8List rawBox(int size, String type, [List<int> payload = const []]) =>
    cat([u32(size), type.codeUnits, payload]);

Uint8List fullBox(String type, int version, int flags, List<int> payload) =>
    box(type, [
      version,
      flags >> 16 & 255,
      flags >> 8 & 255,
      flags & 255,
      ...payload,
    ]);

/// A bit-packed AudioSpecificConfig. [sbrRate] set: explicit hierarchical
/// signalling (AOT 5 or 29 wrapping AOT 2).
Uint8List buildAsc({
  int aot = 2,
  int rateIndex = 4,
  int? explicitRate,
  int channelConfig = 2,
  int? sbrRateIndex,
  int? sbrExplicitRate,
  int? syncSbrRateIndex,
  bool extensionFlag = false,
}) {
  final w = BitWriter();
  void rate(int index, int? explicit) {
    w.put(explicit == null ? index : 15, 4);
    if (explicit != null) w.put(explicit, 24);
  }

  if (aot >= 32) {
    w.put(31, 5);
    w.put(aot - 32, 6);
  } else {
    w.put(aot, 5);
  }
  rate(rateIndex, explicitRate);
  w.put(channelConfig, 4);
  if (aot == 5 || aot == 29) {
    rate(sbrRateIndex ?? rateIndex, sbrExplicitRate);
    w.put(2, 5);
  }
  if (aot == 5 || aot == 29) {
    w.put(0, 3);
  } else {
    w.put(0, 2); // frameLengthFlag, dependsOnCoreCoder
    w.put(extensionFlag ? 1 : 0, 1);
    if (extensionFlag) w.put(0, 1); // extensionFlag3
    if (syncSbrRateIndex != null) {
      w.put(0x2b7, 11);
      w.put(5, 5);
      w.put(1, 1); // sbrPresentFlag
      w.put(syncSbrRateIndex, 4);
    }
  }
  return w.bytes();
}

class BitWriter {
  final _bits = <int>[];

  void put(int value, int n) {
    for (var i = n - 1; i >= 0; i--) {
      _bits.add((value >> i) & 1);
    }
  }

  int get length => _bits.length;

  Uint8List bytes() {
    final out = Uint8List((_bits.length + 7) ~/ 8);
    for (var i = 0; i < _bits.length; i++) {
      if (_bits[i] == 1) out[i >> 3] |= 0x80 >> (i & 7);
    }
    return out;
  }
}

int _len(int n) => n; // descriptor lengths here are all < 128

Uint8List buildEsds(List<int> asc, {int oti = 0x40}) {
  final info = [0x05, _len(asc.length), ...asc];
  final dec = [
    0x04,
    _len(13 + info.length),
    oti,
    0x15, // audio stream
    ...List.filled(11, 0), // buffer size, max and average bitrate
    ...info,
  ];
  final es = [
    0x03,
    _len(3 + dec.length + 3),
    0,
    1,
    0,
    ...dec,
    0x06,
    0x01,
    0x02,
  ];
  return fullBox('esds', 0, 0, es);
}

/// One silent AAC-LC frame of exactly [bytes] bytes (at least 9; a size just
/// above a fill-length boundary may come out 1 byte longer). A single-channel
/// element of silence, then `ID_FIL` elements of zero payload, then `ID_END`.
Uint8List silentFrame(int bytes) {
  const base = [0x21, 0x00, 0x49, 0x90, 0x02, 0x19, 0x00, 0x23, 0x80];
  if (bytes <= base.length) return Uint8List.fromList(base);
  for (var payload = bytes - base.length; ; payload++) {
    final w = BitWriter();
    // The 9-byte frame is 62 bits of element data, then ID_END (111).
    for (var i = 0; i < 62; i++) {
      w.put((base[i >> 3] >> (7 - (i & 7))) & 1, 1);
    }
    var left = payload;
    while (left > 0) {
      final c = left > 269 ? 269 : left;
      w.put(6, 3); // ID_FIL
      if (c < 15) {
        w.put(c, 4);
      } else {
        w.put(15, 4);
        w.put(c - 14, 8);
      }
      w.put(0, c * 8); // extension_type EXT_FILL, zero fill
      left -= c;
    }
    w.put(7, 3); // ID_END
    final out = w.bytes();
    if (out.length >= bytes) return out;
  }
}
