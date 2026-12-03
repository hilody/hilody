import 'dart:typed_data';

import '../../../domain/hls/hls_lines.dart';
import '../../../domain/hls/hls_models.dart' show HlsMediaPlaylist;
import '../../../domain/hls/hls_values.dart' show resolveHlsUri;
import 'hls_timing.dart' show logHlsRawEqual;

final _uriAttr = RegExp(r'URI="([^"]*)"');

/// Whether the request for [target] sends the text the playlist wrote: the
/// path and query of [target] (what `HttpClient` puts in the request line)
/// against the path and query of the playlist line or `URI="..."` attribute
/// that resolves against [base] to [target]. True: sent as written. False:
/// the request line differs (the URL was re-encoded on the way). Null: the
/// playlist is not lexable or no line names [target]. Never logs or returns
/// the text.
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
        // Same location, compared normalised: a request that was
        // re-encoded must still be recognised, to be reported as false.
        if (raw.isEmpty ||
            _normalised(resolveHlsUri(base, raw)) != _normalised(target)) {
          continue;
        }
        return _sentAsWritten(raw, target);
      }
    }
  } on Object {
    return null;
  }
  return null;
}

String _normalised(Uri uri) => Uri.parse(uri.toString()).toString();

// scheme and authority, path, query of a reference (RFC 3986 appendix B).
final _parts = RegExp(
  r'^(?:[A-Za-z][A-Za-z0-9+.\-]*:)?(//[^/?#]*)?([^?#]*)(?:\?([^#]*))?',
);

bool _sentAsWritten(String raw, Uri target) {
  final m = _parts.firstMatch(raw)!;
  final query = m.group(3);
  if (target.hasQuery != (query != null) || target.query != (query ?? '')) {
    return false;
  }
  var path = m.group(2)!;
  if (m.group(1) == null && !path.startsWith('/')) {
    // A relative path is merged with the base: its text ends the sent path.
    while (path.startsWith('./') || path.startsWith('../')) {
      path = path.substring(path.indexOf('/') + 1);
    }
    return path.isEmpty || target.path.endsWith(path);
  }
  return target.path == path;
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
