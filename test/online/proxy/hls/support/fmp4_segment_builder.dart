import 'dart:typed_data';

import 'mp4_bytes.dart';

/// A media segment of [frames] frames per `moof` / `mdat` pair.
Uint8List buildSegment({
  int tfdt = 0,
  int frames = 4,
  int frameBytes = 1500,
  int trackId = 1,
  int moofCount = 1,
  int trafs = 1,
  int tfhdFlags = 0x020000,
  bool trunDataOffset = true,
  bool tfdtV1 = false,
  bool withTfdt = true,
  bool styp = true,
  bool sidx = true,
  bool prft = false,
  bool mdatFirst = false,
  List<Uint8List> extra = const [],
}) {
  final frame = silentFrame(frameBytes);
  final parts = <List<int>>[
    if (styp)
      box(
        'styp',
        ['msdh'.codeUnits, u32(0), 'msdh'.codeUnits].expand((e) => e).toList(),
      ),
    if (sidx) fullBox('sidx', 0, 0, List.filled(28, 0)),
    if (prft) fullBox('prft', 0, 0, List.filled(20, 0)),
  ];
  for (var m = 0; m < moofCount; m++) {
    final mdat = box('mdat', [
      for (var i = 0; i < frames * trafs; i++) ...frame,
    ]);
    Uint8List traf(int t, int off) => box('traf', [
      ...fullBox('tfhd', 0, tfhdFlags, u32(trackId)),
      if (withTfdt)
        ...(tfdtV1
            ? fullBox('tfdt', 1, 0, u64(t))
            : fullBox('tfdt', 0, 0, u32(t))),
      ...fullBox('trun', 0, trunDataOffset ? 0x201 : 0x200, [
        ...u32(frames),
        if (trunDataOffset) ...u32(off),
        for (var i = 0; i < frames; i++) ...u32(frame.length),
      ]),
    ]);
    Uint8List moofWith(int off) => box('moof', [
      ...fullBox('mfhd', 0, 0, u32(m + 1)),
      for (var k = 0; k < trafs; k++)
        ...traf(tfdt + m * frames * 1024, off + k * frames * frame.length),
    ]);
    // The data offset points into the mdat that follows (default-base-is-moof).
    final moof = moofWith(moofWith(0).length + 8);
    parts.addAll(mdatFirst ? [mdat, moof] : [moof, mdat]);
  }
  parts.addAll(extra);
  return cat(parts);
}
