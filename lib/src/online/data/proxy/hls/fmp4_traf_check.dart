import 'dart:typed_data';

import 'flat_refusal.dart';
import 'mp4_boxes.dart';

const _invalid = FlatRefusal(FlatRefusalKind.invalid);

/// Checks one `moof` and returns the `baseMediaDecodeTime` of its first
/// `traf`. Each `traf` needs `tfhd` and `tfdt`; `tfhd` must not carry a base
/// data offset (the flat body moves the bytes, so it would point nowhere);
/// the `tfhd` track id must be [trackId] (the init's); with several `traf` every `trun` needs its own data offset.
int checkMoof(Uint8List b, Mp4Box moof, int trackId) {
  final trafs = [
    for (final c in childrenOf(b, moof))
      if (c.type == 'traf') c,
  ];
  if (trafs.isEmpty) throw _invalid;
  int? first;
  for (final traf in trafs) {
    final kids = childrenOf(b, traf);
    final tfhd = need(kids, 'tfhd');
    needPayload(tfhd, 8);
    if (b.u32(tfhd.payloadStart + 4) != trackId) throw _invalid;
    // flags: 24 bits after the version byte; 0x000001 = base-data-offset.
    if (b.u32(tfhd.payloadStart) & 0x000001 != 0) throw _invalid;
    final tfdt = need(kids, 'tfdt');
    needPayload(tfdt, 8);
    final v1 = b.u8(tfdt.payloadStart) == 1;
    if (v1) needPayload(tfdt, 12);
    final time = v1
        ? b.u64(tfdt.payloadStart + 4)
        : b.u32(tfdt.payloadStart + 4);
    if (time < 0) throw _invalid; // 2^63 or more
    first ??= time;
    if (trafs.length > 1) {
      for (final run in kids.where((k) => k.type == 'trun')) {
        needPayload(run, 4);
        // flags 0x000001 = data-offset-present.
        if (b.u32(run.payloadStart) & 0x000001 == 0) throw _invalid;
      }
    }
  }
  return first!;
}
