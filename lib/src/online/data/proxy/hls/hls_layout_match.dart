import '../../../domain/hls/hls_models.dart' show HlsKey;
import 'hls_open.dart' show HlsFlat;

/// Whether [fresh] is the same virtual file as [old], only reached by other
/// links. The layout header is the init plus the `sidx` with every slot size
/// and duration, so equal header bytes mean the same init, segment count,
/// slot sizes and total; the media sequence is the numbering of the slots;
/// the key state matches when both are clear or both are keyed with the same
/// IV state (key URI may differ after a refresh).
bool sameFlatStream(HlsFlat old, HlsFlat fresh) {
  if (old.mediaSequence != fresh.mediaSequence) return false;
  final oldKey = old.key;
  final freshKey = fresh.key;
  if ((oldKey == null) != (freshKey == null)) return false;
  if (oldKey != null && !HlsKey.sameIv(oldKey.iv, freshKey!.iv)) return false;
  final a = old.layout.header;
  final b = fresh.layout.header;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
