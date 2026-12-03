import 'dart:typed_data';

import 'mp4_bytes.dart';

export 'fmp4_segment_builder.dart';
export 'mp4_bytes.dart';

/// An init segment. Knobs for the refusal tests.
Uint8List buildInit({
  int trackId = 1,
  int sampleRate = 44100,
  int rateIndex = 4,
  int? explicitRate,
  int channels = 2,
  int channelConfig = 2,
  int aot = 2,
  int? sbrRateIndex,
  int? mdhdTimescale,
  int? mp4aRate,
  int? mp4aChannels,
  List<int>? asc,
  int oti = 0x40,
  String handler = 'soun',
  String codec = 'mp4a',
  bool mvex = true,
  bool externalDref = false,
  int traks = 1,
  int? elstMediaTime,
  bool tkhdV1 = false,
  int truncateEsds = 0,
  List<Uint8List> beforeMoov = const [],
  List<Uint8List> afterMoov = const [],
  bool ftypFirst = true,
  int moovCount = 1,
  List<Uint8List> moovExtra = const [],
  int sampleCount = 0,
  int chunkCount = 0,
  bool shortHdlr = false,
}) {
  final ascBytes =
      asc ??
      buildAsc(
        aot: aot,
        rateIndex: rateIndex,
        explicitRate: explicitRate,
        channelConfig: channelConfig,
        sbrRateIndex: sbrRateIndex,
      );
  var esds = buildEsds(ascBytes, oti: oti);
  if (truncateEsds > 0) {
    esds = esds.sublist(0, esds.length - truncateEsds);
    ByteData.sublistView(esds).setUint32(0, esds.length);
  }
  final entry = box(codec, [
    ...List.filled(6, 0), ...u16(1), // reserved, data_reference_index
    ...List.filled(8, 0), // version, revision, vendor
    ...u16(mp4aChannels ?? channels), ...u16(16), ...u16(0), ...u16(0),
    ...u32((mp4aRate ?? sampleRate) << 16),
    ...esds,
  ]);
  final stbl = box('stbl', [
    ...fullBox('stsd', 0, 0, [...u32(1), ...entry]),
    ...fullBox('stts', 0, 0, u32(0)),
    ...fullBox('stsc', 0, 0, u32(0)),
    ...fullBox('stsz', 0, 0, [...u32(0), ...u32(sampleCount)]),
    ...fullBox('stco', 0, 0, u32(chunkCount)),
  ]);
  final dref = fullBox('dref', 0, 0, [
    ...u32(1),
    ...fullBox('url ', 0, externalDref ? 0 : 1, externalDref ? [0x61, 0] : []),
  ]);
  final minf = box('minf', [
    ...fullBox('smhd', 0, 0, u32(0)),
    ...box('dinf', dref),
    ...stbl,
  ]);
  final ts = mdhdTimescale ?? sampleRate;
  final mdia = box('mdia', [
    ...fullBox('mdhd', 0, 0, [
      ...u32(0),
      ...u32(0),
      ...u32(ts),
      ...u32(0),
      ...u16(0),
      ...u16(0),
    ]),
    ...fullBox(
      'hdlr',
      0,
      0,
      shortHdlr
          ? u32(0)
          : [...u32(0), ...handler.codeUnits, ...List.filled(12, 0), 0],
    ),
    ...minf,
  ]);
  Uint8List trak() => box('trak', [
    ...(tkhdV1
        ? fullBox('tkhd', 1, 7, [
            ...u64(0),
            ...u64(0),
            ...u32(trackId),
            ...List.filled(64, 0),
          ])
        : fullBox('tkhd', 0, 7, [
            ...u32(0),
            ...u32(0),
            ...u32(trackId),
            ...List.filled(64, 0),
          ])),
    ...(elstMediaTime == null
        ? box('edts')
        : box(
            'edts',
            fullBox('elst', 0, 0, [
              ...u32(1),
              ...u32(0),
              ...u32(elstMediaTime),
              ...u16(1),
              ...u16(0),
            ]),
          )),
    ...mdia,
  ]);
  final moov = box('moov', [
    ...moovExtra.expand((e) => e),
    ...fullBox('mvhd', 0, 0, [
      ...u32(0),
      ...u32(0),
      ...u32(1000), // timescale
      ...List.filled(84, 0),
    ]),
    for (var i = 0; i < traks; i++) ...trak(),
    if (mvex)
      ...box(
        'mvex',
        fullBox('trex', 0, 0, [
          ...u32(trackId),
          ...u32(1),
          ...u32(1024),
          ...u32(0),
          ...u32(0),
        ]),
      ),
  ]);
  final ftyp = box('ftyp', [
    ...'iso6'.codeUnits,
    ...u32(0),
    ...'iso6mp41'.codeUnits,
  ]);
  return cat([
    if (ftypFirst) ftyp,
    for (final b in beforeMoov) b,
    for (var i = 0; i < moovCount; i++) moov,
    for (final b in afterMoov) b,
  ]);
}
