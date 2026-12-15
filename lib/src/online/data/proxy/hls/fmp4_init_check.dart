import 'dart:math' as math;
import 'dart:typed_data';

import '../../../../playback/data/stream_proxy/media_sniff.dart';
import 'fmp4_aac_config.dart';
import 'flat_refusal.dart';
import 'mp4_boxes.dart';

const _invalid = FlatRefusal(FlatRefusalKind.invalid);
const _unsupported = FlatRefusal(FlatRefusalKind.unsupportedCodec);

/// Top-level boxes that may sit next to `ftyp` and `moov`; dropped from the
/// header.
const _droppable = {'free', 'skip', 'udta', 'meta'};

/// What the flat layout needs to know about the audio track of an init
/// segment.
class InitFacts {
  const InitFacts({
    required this.trackId,
    required this.timescale,
    required this.sampleRate,
    required this.channels,
    required this.header,
    this.topLevelTypes = const [],
  });

  final int trackId;
  final int timescale;

  /// `max(mp4a rate, mdhd timescale, ASC rate, SBR rate)`: over-estimating is
  /// safe, it only makes slots bigger.
  final int sampleRate;

  /// `max(mp4a channelcount, ASC channels)`.
  final int channels;

  /// `ftyp` + `moov`, byte for byte.
  final Uint8List header;

  /// Types of the top-level boxes as read (for the live log; no bytes).
  final List<String> topLevelTypes;
}

/// Checks [bytes] (an fMP4 init segment) and returns its [InitFacts], or
/// throws [FlatRefusal].
InitFacts checkInit(Uint8List bytes) {
  // ftyp, moov and a few droppable boxes: a small cap is plenty.
  final top = readBoxes(bytes, 0, bytes.length, maxBoxes: 16);
  if (top.isEmpty || top.first.type != 'ftyp') throw _invalid;
  final moov = need(top, 'moov');
  for (final b in top) {
    if (b.type != 'ftyp' && b.type != 'moov' && !_droppable.contains(b.type)) {
      throw _invalid;
    }
  }
  // The demuxer is pinned to mov, but a playlist hiding in moov metadata
  // still never goes through.
  if (hasPlaylistMarker(Uint8List.sublistView(bytes, moov.start, moov.end))) {
    throw const FlatRefusal(FlatRefusalKind.playlistMarker);
  }
  final kids = childrenOf(bytes, moov);
  need(kids, 'mvex');
  final traks = kids.where((b) => b.type == 'trak').toList();
  if (traks.length != 1) throw _invalid;
  final facts = _trackFacts(bytes, traks.single);
  final header = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(bytes, top.first.start, top.first.end))
    ..add(Uint8List.sublistView(bytes, moov.start, moov.end));
  return InitFacts(
    trackId: facts.trackId,
    timescale: facts.timescale,
    sampleRate: facts.sampleRate,
    channels: facts.channels,
    header: header.takeBytes(),
    topLevelTypes: [for (final b in top) b.type],
  );
}

/// Version-dependent offset of the field after the two timestamps of `tkhd`
/// and `mdhd` (relative to the box payload).
int _afterTimes(Uint8List b, Mp4Box box) {
  needPayload(box, 4);
  final at = b.u8(box.payloadStart) == 1 ? 20 : 12;
  needPayload(box, at + 4);
  return at;
}

InitFacts _trackFacts(Uint8List b, Mp4Box trak) {
  final tk = childrenOf(b, trak);
  final tkhd = need(tk, 'tkhd');
  final trackId = b.u32(tkhd.payloadStart + _afterTimes(b, tkhd));
  final mdia = need(tk, 'mdia');
  final md = childrenOf(b, mdia);
  final mdhd = need(md, 'mdhd');
  final timescale = b.u32(mdhd.payloadStart + _afterTimes(b, mdhd));
  if (timescale <= 0 || trackId <= 0) throw _invalid;
  final hdlr = need(md, 'hdlr');
  needPayload(hdlr, 12);
  if (String.fromCharCodes(b, hdlr.payloadStart + 8, hdlr.payloadStart + 12) !=
      'soun') {
    throw _unsupported;
  }
  final minf = childrenOf(b, need(md, 'minf'));
  _checkDref(b, need(childrenOf(b, need(minf, 'dinf')), 'dref'));
  final stbl = childrenOf(b, need(minf, 'stbl'));
  final stsd = need(stbl, 'stsd');
  needPayload(stsd, 8);
  _checkEmptyTables(b, stbl);
  if (b.u32(stsd.payloadStart + 4) != 1) throw _unsupported;
  final entries = childrenOf(b, stsd, skip: 8);
  if (entries.length != 1 || entries.single.type != 'mp4a') {
    throw _unsupported;
  }
  final mp4a = entries.single;
  needPayload(mp4a, 28);
  final p = mp4a.payloadStart;
  if (b.u16(p + 8) != 0) throw _unsupported; // QuickTime sound versions
  final channelCount = b.u16(p + 16);
  if (channelCount > 8) throw _unsupported;
  final mp4aRate = b.u16(p + 24); // integer part of the 16.16 rate
  final esds = need(childrenOf(b, mp4a, skip: 28), 'esds');
  final asc = parseEsds(b, esds);
  final rate = [mp4aRate, timescale, asc.rate, asc.sbrRate].reduce(math.max);
  // The 96 000 cap also bounds the mdhd timescale. Lifting it needs the
  // overflow guards ExoPlayer has: `subsegment_duration` below 2^32, a split
  // `expectedTfdt` multiplication, and a bounded timescale.
  if (rate < 8000 || rate > 96000) throw _unsupported;
  return InitFacts(
    trackId: trackId,
    timescale: timescale,
    sampleRate: rate,
    channels: math.max(channelCount, asc.channels),
    header: Uint8List(0),
  );
}

void _checkDref(Uint8List b, Mp4Box dref) {
  final entries = childrenOf(b, dref, skip: 8);
  if (entries.isEmpty || entries.length != b.u32(dref.payloadStart + 4)) {
    throw _invalid;
  }
  for (final e in entries) {
    needPayload(e, 4);
    // `url ` with the self-contained flag: the media is in this very file.
    if (e.type != 'url ' || b.u8(e.payloadStart + 3) & 1 == 0) {
      throw _invalid;
    }
  }
}

/// CMAF requires empty sample tables: samples in `moov` would be read at
/// absolute offsets that, in the flat body, land in the `sidx` or the slots.
void _checkEmptyTables(Uint8List b, List<Mp4Box> stbl) {
  // (box, offset of the count in the payload, payload length it needs)
  const counts = {'stts': 4, 'stsc': 4, 'stco': 4, 'co64': 4, 'stsz': 8};
  for (final entry in counts.entries) {
    final box = only(stbl, entry.key);
    if (box == null) continue;
    needPayload(box, entry.value + 4);
    if (b.u32(box.payloadStart + entry.value) != 0) throw _invalid;
  }
}
