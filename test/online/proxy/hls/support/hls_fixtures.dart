import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/online/data/proxy/install_view.dart';
import 'package:kanaru/src/online/data/proxy/upstream_fetch.dart'
    show UpstreamResult;
import 'package:kanaru/src/online/domain/contract/stream_answer.dart';

import '../../support/proxy_harness.dart' show declaredHosts;

/// The install every HLS test acts for.
final testView = InstallView(
  installId: 'plugin-0123456789abcdef0123456789abcdef',
  name: 'Test Source',
  installedAt: 1,
  account: null,
  manifestHosts: declaredHosts,
  consentedHosts: declaredHosts,
);

/// An install that declares only the stream host.
final streamOnlyView = InstallView(
  installId: testView.installId,
  name: testView.name,
  installedAt: 1,
  account: null,
  manifestHosts: const {'stream.example.test'},
  consentedHosts: const {'stream.example.test'},
);

/// The answer a plugin gives for the playlist at [path] of the main host.
StreamAnswer hlsAnswer([
  String path = '/media.m3u8',
  Map<String, String> headers = const {},
]) => StreamAnswer(
  url: Uri.parse('https://stream.example.test$path'),
  headers: headers,
  mimeType: 'application/vnd.apple.mpegurl',
  container: StreamContainer.mp4,
);

/// A SoundCloud-shaped VOD media playlist: one `EXT-X-MAP`, [segments]
/// segments of [seconds] each, resolved against the playlist URL unless
/// [host] gives an absolute origin. [extra] lines go after the header.
String mediaText({
  int segments = 3,
  String seconds = '10.000',
  String? host,
  String? map = 'init.mp4',
  String mapAttrs = '',
  bool endlist = true,
  String extra = '',
  String Function(int i)? segmentTag,
}) {
  final base = host == null ? '' : 'https://$host/';
  final b = StringBuffer('#EXTM3U\n#EXT-X-VERSION:6\n')
    ..write('#EXT-X-TARGETDURATION:60\n#EXT-X-PLAYLIST-TYPE:VOD\n')
    ..write('#EXT-X-MEDIA-SEQUENCE:0\n');
  if (map != null) b.write('#EXT-X-MAP:URI="$base$map"$mapAttrs\n');
  b.write(extra);
  for (var i = 0; i < segments; i++) {
    b
      ..write(segmentTag?.call(i) ?? '')
      ..write('#EXTINF:$seconds,\n${base}seg/$i.m4s\n');
  }
  if (endlist) b.write('#EXT-X-ENDLIST\n');
  return b.toString();
}

/// A Niconico-shaped master: video variants that name an audio group, and the
/// `EXT-X-MEDIA` renditions of that group.
String masterText({String audioUri = 'audio.m3u8', String? host}) {
  final base = host == null ? '' : 'https://$host/';
  return '#EXTM3U\n'
      '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="main",DEFAULT=YES,'
      'URI="$base$audioUri"\n'
      '#EXT-X-STREAM-INF:BANDWIDTH=900000,CODECS="avc1.4d401f,mp4a.40.2",'
      'AUDIO="a"\n${base}video.m3u8\n';
}

/// The failure code of [r]: `ok` for a value, null for a cancel.
String? failureCode<T>(UpstreamResult<T> r) => switch (r) {
  Err(:final error) => error?.code,
  Ok() => 'ok',
};

/// The value of [r], which must be `Ok`.
T okValue<T>(UpstreamResult<T> r) => (r as Ok<T, dynamic>).value;
