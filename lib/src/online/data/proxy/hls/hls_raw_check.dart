import 'dart:typed_data';

import '../../../domain/hls/hls_lines.dart';
import '../../../domain/hls/hls_models.dart' show HlsMediaPlaylist;
import 'hls_timing.dart' show hlsRawEqual, logHlsRawEqual;

final _uriAttr = RegExp(r'URI="([^"]*)"');

/// Whether the playlist text that names [target] (a URI line or a `URI="..."`
/// attribute that resolves against [base] to it) equals the URL string the
/// app requests. Null when the playlist is not lexable or no line names it.
/// Never logs or returns the text.
bool? rawEqualOf(Uint8List playlist, Uri base, Uri target) {
  try {
    for (final line in lexHlsPlaylist(playlist)) {
      final candidates = switch (line) {
        HlsUriLine(:final text) => [text],
        HlsTag(:final value?) => [
          for (final m in _uriAttr.allMatches(value)) m.group(1)!,
        ],
        HlsTag() => const <String>[],
      };
      for (final raw in candidates) {
        final resolved = Uri.tryParse(raw);
        if (resolved != null && base.resolveUri(resolved) == target) {
          return hlsRawEqual(raw, target);
        }
      }
    }
  } on Object {
    return null;
  }
  return null;
}

/// Logs whether the playlist text of the first segment and of the init equals
/// the URL requested for it; [mediaRaw] is the variant's flag (null: no
/// variant was followed, logged `n/a`). Skipped for a playlist over
/// [maxBytes]: it is not lexed a second time.
void logHlsRaw(
  Uint8List bytes,
  Uri base,
  HlsMediaPlaylist media,
  bool? mediaRaw, {
  required int maxBytes,
}) {
  if (bytes.length > maxBytes || media.segments.isEmpty) return;
  final first = media.segments.first;
  logHlsRawEqual(
    media: mediaRaw,
    init: first.init == null ? null : rawEqualOf(bytes, base, first.init!.uri),
    segment: rawEqualOf(bytes, base, first.uri),
  );
}
