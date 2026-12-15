import '../../../domain/hls/hls_limits.dart';
import '../../../domain/hls/hls_models.dart';
import '../../../domain/hls/hls_refusal.dart';

/// One EXTINF longer than this cannot be flattened.
const flatMaxSegmentDuration = Duration(seconds: 60);

/// Checks that [media] can be flattened into one fMP4 body and returns its
/// one `EXT-X-MAP` section and its optional single `AES-128` key. [hasGap]:
/// the playlist holds `EXT-X-GAP`.
///
/// 1 to [hlsMaxSegments] segments; no byte range, discontinuity or gap; every
/// segment under the same unencrypted whole-resource init section and the same
/// key state (all clear or all under one `HlsKey`); every duration in
/// (0, 60 s]. Throws [HlsRefusal]. Liveness, non-AES ciphers (`protected`),
/// and the 24 h total are the parser's.
({HlsInitSection init, HlsKey? key}) checkFlatRules(
  HlsMediaPlaylist media, {
  required bool hasGap,
}) {
  final segments = media.segments;
  if (segments.isEmpty) throw const HlsRefusal(HlsRefusalKind.invalid);
  if (segments.length > hlsMaxSegments) {
    throw const HlsRefusal(HlsRefusalKind.tooLarge);
  }
  if (hasGap) throw const HlsRefusal(HlsRefusalKind.invalid);
  final init = segments.first.init;
  if (init == null || init.byteRange != null || init.key != null) {
    throw const HlsRefusal(HlsRefusalKind.invalid);
  }
  final key = segments.first.key;
  for (final s in segments) {
    final d = s.duration;
    if (s.byteRange != null ||
        s.discontinuity ||
        s.init != init ||
        s.key != key ||
        d <= Duration.zero ||
        d > flatMaxSegmentDuration) {
      throw const HlsRefusal(HlsRefusalKind.invalid);
    }
  }
  return (init: init, key: key);
}
