import 'dart:math' as math;
import 'dart:typed_data';

import 'flat_refusal.dart';
import 'fmp4_traf_check.dart';
import '../../../../playback/data/stream_proxy/media_sniff.dart';
import 'mp4_boxes.dart';

const _allowed = {'styp', 'sidx', 'prft', 'moof', 'mdat'};
const _stripped = {'styp', 'sidx'};
const maxMoofs = 64;

/// A segment that passed [checkSegment].
class CheckedSegment {
  const CheckedSegment(this.bytes, this.firstTfdt, this.driftMs);

  /// The segment without `styp` / `sidx`: what goes into its slot.
  final Uint8List bytes;
  final int firstTfdt;

  /// `|first tfdt - expected|` in ms, for the caller to log when above 100.
  final int driftMs;
}

/// Checks a media segment of a flattened HLS stream and strips it.
///
/// [maxBytes] caps the stripped length; [expectedTfdt] is the sum of the
/// EXTINF before this segment in [timescale] units; [extinfUs] is this
/// segment's EXTINF; [trackId] is the init's track. Only a gross timeline mismatch refuses
/// (see [FlatRefusalKind.timeline]).
CheckedSegment checkSegment(
  Uint8List bytes, {
  required int maxBytes,
  required int expectedTfdt,
  required int timescale,
  required int extinfUs,
  required int trackId,
}) {
  final List<Mp4Box> top;
  try {
    // At most maxMoofs pairs plus styp / sidx / prft around them.
    top = readBoxes(bytes, 0, bytes.length, maxBoxes: 2 * maxMoofs + 8);
  } on FlatRefusal {
    final head = Uint8List.sublistView(bytes, 0, math.min(bytes.length, 4096));
    throw FlatRefusal(
      hasPlaylistMarker(head)
          ? FlatRefusalKind.playlistMarker
          : FlatRefusalKind.invalid,
    );
  }
  var moofs = 0;
  var wantMdat = false;
  var length = 0;
  int? firstTfdt;
  for (final box in top) {
    if (!_allowed.contains(box.type)) {
      throw const FlatRefusal(FlatRefusalKind.invalid);
    }
    if (wantMdat && box.type != 'mdat') {
      throw const FlatRefusal(FlatRefusalKind.invalid);
    }
    if (box.type == 'moof') {
      if (++moofs > maxMoofs) throw const FlatRefusal(FlatRefusalKind.invalid);
      final t = checkMoof(bytes, box, trackId);
      firstTfdt ??= t;
      wantMdat = true;
    } else if (box.type == 'mdat') {
      if (!wantMdat) throw const FlatRefusal(FlatRefusalKind.invalid);
      wantMdat = false;
    }
    if (box.type != 'mdat' &&
        hasPlaylistMarker(Uint8List.sublistView(bytes, box.start, box.end))) {
      throw const FlatRefusal(FlatRefusalKind.playlistMarker);
    }
    if (!_stripped.contains(box.type)) length += box.size;
  }
  if (moofs == 0 || wantMdat) throw const FlatRefusal(FlatRefusalKind.invalid);
  if (length > maxBytes) throw const FlatRefusal(FlatRefusalKind.tooLarge);

  final tfdt = firstTfdt!;
  final delta = (tfdt - expectedTfdt).abs();
  final allowed = [
    timescale,
    expectedTfdt ~/ 100,
    extinfUs * timescale ~/ 2000000,
  ].reduce(math.max);
  if (delta > allowed) throw const FlatRefusal(FlatRefusalKind.timeline);

  final out = BytesBuilder(copy: false);
  for (final box in top) {
    if (!_stripped.contains(box.type)) {
      out.add(Uint8List.sublistView(bytes, box.start, box.end));
    }
  }
  return CheckedSegment(out.takeBytes(), tfdt, delta * 1000 ~/ timescale);
}
