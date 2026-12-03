import 'dart:typed_data';

import 'flat_refusal.dart';
import 'fmp4_init_check.dart';

/// `reference_count` of a `sidx` is 16 bits.
const maxFlatSegments = 65535;

/// One segment's EXTINF: an hour. Far above any real stream; keeps the slot
/// math far from overflow.
const maxSegmentUs = 3600 * 1000000;

/// The virtual body of a flattened HLS stream:
/// `ftyp moov sidx slot_0 ... slot_n-1`, every slot a stripped segment padded
/// with a `free` box up to its fixed size. Only the header is ever held in
/// memory; sizes and offsets are numbers (Int64 prefix sums).
class FlatLayout {
  FlatLayout._(this.facts, this.header, this._slotStart, this._prefixUs);

  /// Builds the layout from the init [facts] and each segment's EXTINF in
  /// microseconds. Refuses (`tooLarge`) more than [maxFlatSegments] segments
  /// or a slot that would not fit the 31-bit `sidx` size.
  factory FlatLayout.build(InitFacts facts, List<int> durationsUs) {
    final n = durationsUs.length;
    if (n == 0 || n > maxFlatSegments) {
      throw const FlatRefusal(FlatRefusalKind.tooLarge);
    }
    final slots = List<int>.filled(n, 0);
    final prefix = Int64List(n + 1);
    for (var i = 0; i < n; i++) {
      final d = durationsUs[i];
      if (d <= 0) throw const FlatRefusal(FlatRefusalKind.invalid);
      if (d > maxSegmentUs) throw const FlatRefusal(FlatRefusalKind.tooLarge);
      slots[i] = slotSize(d, facts.sampleRate, facts.channels);
      if (slots[i] < 0 || slots[i] >= 0x80000000) {
        throw const FlatRefusal(FlatRefusalKind.tooLarge);
      }
      prefix[i + 1] = prefix[i] + d;
    }
    final sidx = _sidx(facts, slots, durationsUs);
    final header = Uint8List(facts.header.length + sidx.length)
      ..setAll(0, facts.header)
      ..setAll(facts.header.length, sidx);
    final starts = Int64List(n + 1)..[0] = header.length;
    for (var i = 0; i < n; i++) {
      starts[i + 1] = starts[i] + slots[i];
    }
    return FlatLayout._(facts, header, starts, prefix);
  }

  /// `(ceil(d x sr / 1024) + 2) x (768 x ch + 16) + 4096`: the worst AAC-LC
  /// frame (768 B per channel) plus a 16 B `trun` entry per frame, two spare
  /// frames and 4 KiB of boxes.
  static int slotSize(int durationUs, int sampleRate, int channels) {
    const frame = 1024 * 1000000;
    final frames = (durationUs * sampleRate + frame - 1) ~/ frame;
    return (frames + 2) * (768 * channels + 16) + 4096;
  }

  final InitFacts facts;

  /// `ftyp` + `moov` + the global `sidx`.
  final Uint8List header;
  final Int64List _slotStart;
  final Int64List _prefixUs;

  int get initLength => header.length;
  int get segmentCount => _slotStart.length - 1;

  /// Length of the whole virtual body.
  int get total => _slotStart.last;

  int slotStart(int i) => _slotStart[i];
  int slotSizeOf(int i) => _slotStart[i + 1] - _slotStart[i];

  /// The slot holding byte [offset], null in the header and at or after
  /// [total].
  int? slotAt(int offset) {
    if (offset < initLength || offset >= total) return null;
    var lo = 0;
    var hi = segmentCount - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_slotStart[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// The `free` box that pads slot [i] after a [segmentLength]-byte segment
  /// (size `slot - segmentLength`, at least 8: a longer segment is refused).
  Uint8List freeHeader(int i, int segmentLength) {
    final pad = slotSizeOf(i) - segmentLength;
    if (segmentLength < 0 || pad < 8) {
      throw const FlatRefusal(FlatRefusalKind.tooLarge);
    }
    return Uint8List(8)
      ..buffer.asByteData().setUint32(0, pad)
      ..setAll(4, const [0x66, 0x72, 0x65, 0x65]);
  }

  /// The `tfdt` segment [i] should start at: sum of EXTINF before it, in
  /// timescale units.
  int expectedTfdt(int i) => _prefixUs[i] * facts.timescale ~/ 1000000;

  int durationUs(int i) => _prefixUs[i + 1] - _prefixUs[i];
}

/// `sidx` v0: reference_ID = track id, timescale = mdhd, earliest presentation
/// time 0, first offset 0, one media reference per slot (size = slot, duration
/// = round(EXTINF x timescale), starts with SAP type 1).
Uint8List _sidx(InitFacts f, List<int> slots, List<int> durationsUs) {
  final n = slots.length;
  final out = Uint8List(32 + 12 * n);
  final d = ByteData.sublistView(out)
    ..setUint32(0, out.length)
    ..setUint32(4, 0x73696478) // 'sidx'
    ..setUint32(12, f.trackId)
    ..setUint32(16, f.timescale)
    ..setUint16(30, n);
  for (var i = 0; i < n; i++) {
    final at = 32 + 12 * i;
    d
      ..setUint32(at, slots[i])
      ..setUint32(at + 4, (durationsUs[i] * f.timescale + 500000) ~/ 1000000)
      ..setUint32(at + 8, 0x90000000);
  }
  return out;
}
