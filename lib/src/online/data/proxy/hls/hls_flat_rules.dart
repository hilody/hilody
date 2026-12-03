import '../../../domain/hls/hls_limits.dart';
import '../../../domain/hls/hls_models.dart';
import '../../../domain/hls/hls_refusal.dart';

/// One EXTINF longer than this cannot be flattened.
const flatMaxSegmentDuration = Duration(seconds: 60);

/// Checks that [media] can be flattened into one fMP4 body and returns its
/// one `EXT-X-MAP` section. [hasGap]: the playlist holds `EXT-X-GAP`.
///
/// 1 to [hlsMaxSegments] segments; no key (any cipher is `protected` for
/// now); no byte range, discontinuity or gap; every segment under the same
/// whole-resource init section; every duration in (0, 60 s]. Throws
/// [HlsRefusal]. Liveness and the 24 h total are the parser's.
HlsInitSection checkFlatRules(HlsMediaPlaylist media, {required bool hasGap}) {
  final segments = media.segments;
  if (segments.isEmpty) throw const HlsRefusal(HlsRefusalKind.invalid);
  if (segments.length > hlsMaxSegments) {
    throw const HlsRefusal(HlsRefusalKind.tooLarge);
  }
  // A key anywhere means protected, before any other finding.
  for (final s in segments) {
    if (s.key != null || s.init?.key != null) {
      throw const HlsRefusal(HlsRefusalKind.protected);
    }
  }
  if (hasGap) throw const HlsRefusal(HlsRefusalKind.invalid);
  final init = segments.first.init;
  if (init == null || init.byteRange != null) {
    throw const HlsRefusal(HlsRefusalKind.invalid);
  }
  for (final s in segments) {
    final d = s.duration;
    if (s.byteRange != null ||
        s.discontinuity ||
        s.init != init ||
        d <= Duration.zero ||
        d > flatMaxSegmentDuration) {
      throw const HlsRefusal(HlsRefusalKind.invalid);
    }
  }
  return init;
}
