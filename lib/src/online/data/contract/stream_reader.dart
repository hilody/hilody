import '../../../plugins/domain/net/link_port.dart';
import '../../../plugins/domain/net/plugin_fetch_rules.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/online_output_exception.dart';
import '../../domain/contract/stream_answer.dart';
import 'output_json.dart';

/// Reads the output of `stream`: `{url, headers?, mimeType, bitrate?,
/// expiresAtMs?}`. The url and headers are checked first, so a bad url is
/// invalid whatever the type. A well-formed type this app cannot play (wav,
/// aac, `video/mp2t`) reads as [StreamUnsupported]. Throws
/// [OnlineOutputException] for a bad `url`, `headers` or `mimeType`.
StreamRead readStreamOutput(String json) {
  final data = decodeOutput(json);
  if (data is! Map) {
    throw const OnlineOutputException('stream output must be an object');
  }
  final url = _streamUrl(data['url']);
  final headers = _streamHeaders(data['headers']);
  final mimeType = data['mimeType'];
  if (mimeType is! String) {
    throw const OnlineOutputException('mimeType must be a string');
  }
  if (mimeType.length > _maxMimeChars || _control.hasMatch(mimeType)) {
    throw const OnlineOutputException('mimeType is too long or has controls');
  }
  final type = mimeType.split(';').first.trim().toLowerCase();
  if (!_wellFormed.hasMatch(type)) {
    throw const OnlineOutputException('mimeType is not an audio or video type');
  }
  final container = _containers[type];
  if (container == null) return StreamUnsupported(type);
  final expiresAtMs = positiveInt(data['expiresAtMs']);
  return StreamPlayable(
    StreamAnswer(
      url: url,
      headers: Map.unmodifiable(headers),
      mimeType: type,
      container: container,
      bitrate: positiveInt(data['bitrate']),
      expiresAt: expiresAtMs == null || expiresAtMs > _maxEpochMs
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expiresAtMs, isUtc: true),
    ),
  );
}

// The latest instant a DateTime holds.
const _maxEpochMs = 8640000000000000;

// A media type of a family that can carry audio; the HLS types are
// `application/*` or `audio/*`.
final _wellFormed = RegExp(r'^(audio|video|application)/[a-z0-9!#$&^_.+-]+$');

// The whole value, parameters included, stays short and free of controls.
// Only the normalised `type/subtype` is kept: the player needs the container,
// and parameters (`; codecs=...`) would be plugin text reaching headers/logs.
const _maxMimeChars = 200;
final _control = RegExp(r'\p{Cc}', unicode: true);

// Types the player has a demuxer for, plus the HLS playlist types (the proxy
// flattens those into one fMP4 body). Anything else is unsupported.
const _containers = {
  'audio/mpeg': StreamContainer.mp3,
  'audio/mp3': StreamContainer.mp3,
  'audio/mp4': StreamContainer.mp4,
  'audio/x-m4a': StreamContainer.mp4,
  'video/mp4': StreamContainer.mp4,
  'audio/webm': StreamContainer.webm,
  'video/webm': StreamContainer.webm,
  'audio/x-matroska': StreamContainer.webm,
  'audio/flac': StreamContainer.flac,
  'audio/x-flac': StreamContainer.flac,
  'audio/ogg': StreamContainer.ogg,
  'application/ogg': StreamContainer.ogg,
  'audio/opus': StreamContainer.ogg,
  'audio/vorbis': StreamContainer.ogg,
  'application/vnd.apple.mpegurl': StreamContainer.hls,
  'application/x-mpegurl': StreamContainer.hls,
  'audio/mpegurl': StreamContainer.hls,
  'audio/x-mpegurl': StreamContainer.hls,
};

Uri _streamUrl(Object? value) {
  const problem = OnlineOutputException(
    'url must be absolute https without port or user info',
  );
  if (value is! String || tokenBytes(value) > maxTokenBytes) throw problem;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.hasPort ||
      writesPort(value) ||
      uri.userInfo.isNotEmpty) {
    throw problem;
  }
  return uri;
}

/// The headers to send: filtered like any plugin request header, then
/// without `range` and `if-range`, which the player decides.
Map<String, String> _streamHeaders(Object? value) {
  if (value == null) return const {};
  if (value is! Map || value.length > maxStreamHeaders) {
    throw const OnlineOutputException(
      'headers must be an object of at most $maxStreamHeaders strings',
    );
  }
  final requested = <(String, String)>[];
  for (final MapEntry(:key, :value) in value.entries) {
    if (key is! String || value is! String) {
      throw const OnlineOutputException('headers values must be strings');
    }
    requested.add((key, value));
  }
  final checked = pluginRequestHeaders(requested);
  if (checked == null) {
    throw const OnlineOutputException('headers has a bad name or value');
  }
  return {...checked.headers}
    ..remove('range')
    ..remove('if-range');
}
