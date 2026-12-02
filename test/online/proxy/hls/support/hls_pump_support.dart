import 'dart:async';
import 'dart:typed_data';

import 'package:kanaru/src/online/data/proxy/body_stream.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_layout.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_body_pump.dart';

import 'hls_rig.dart';

/// A pump for [from]..[end] of the playthrough opened for [u].
HlsBodyPump pumpFor(HlsRig rig, Uri u, int from, int end) => HlsBodyPump(
  rig.w.playthroughs,
  rig.w.playthroughs.lookup(rig.w.key(u))!,
  from: from,
  end: end,
);

FlatLayout layoutFor(HlsRig rig, Uri u) =>
    rig.w.playthroughs.lookup(rig.w.key(u))!.hls!.layout;

/// Reads [pump] to its end; `cut` is true when it ended short.
Future<({Uint8List bytes, bool cut})> drainPump(HlsBodyPump pump) async {
  final got = BytesBuilder(copy: false);
  var cut = false;
  try {
    await for (final c in pump.stream) {
      got.add(c);
    }
  } on BodyCut {
    cut = true;
  }
  return (bytes: got.takeBytes(), cut: cut);
}

/// Slot [k] as it must read: segment, `free` header, zeros.
Uint8List slotFor(FlatLayout l, int k) {
  final seg = segmentBytes(k, strip: true);
  final out = Uint8List(l.slotSizeOf(k))..setAll(0, seg);
  out.setAll(seg.length, l.freeHeader(k, seg.length));
  return out;
}
