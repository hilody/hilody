/// Path helpers for the `source-cloud` loopback proxy route.
///
/// Shape: `http://127.0.0.1:<port>/<token>/source-cloud/<uid>/<trackId>`.
/// Requests carry only the account uid and numeric track id; locators and
/// server URLs never appear on the loopback wire.
const cloudProxyRoute = 'source-cloud';

typedef CloudProxyTarget = ({String uid, int trackId});

Uri buildCloudProxyUrl(int port, String token, String uid, int trackId) => Uri(
  scheme: 'http',
  host: '127.0.0.1',
  port: port,
  pathSegments: [token, cloudProxyRoute, uid, '$trackId'],
);

/// Validates the request segments and raw path against the canonical spelling.
CloudProxyTarget? matchCloudProxyPath(
  List<String> segments,
  String rawPath, {
  required String token,
}) {
  if (segments.length != 4) return null;
  if (segments[0] != token || segments[1] != cloudProxyRoute) return null;
  final uid = segments[2];
  if (uid.isEmpty || uid == '.' || uid == '..') return null;
  final rawId = segments[3];
  final trackId = int.tryParse(rawId);
  if (trackId == null || trackId <= 0 || rawId != '$trackId') return null;
  final expected = buildCloudProxyUrl(1, token, uid, trackId).path;
  if (rawPath != expected) return null;
  return (uid: uid, trackId: trackId);
}

/// Canonical URL key for failure memory and live playthrough lookup.
String? canonicalCloudProxyUrl(Uri uri) {
  if (uri.scheme != 'http' ||
      uri.host != '127.0.0.1' ||
      !uri.hasPort ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.userInfo.isEmpty == false) {
    return null;
  }
  final segments = uri.pathSegments;
  if (segments.length != 4 || segments[1] != cloudProxyRoute) return null;
  final uid = segments[2];
  final trackId = int.tryParse(segments[3]);
  if (uid.isEmpty ||
      uid == '.' ||
      uid == '..' ||
      trackId == null ||
      trackId <= 0 ||
      segments[3] != '$trackId') {
    return null;
  }
  return buildCloudProxyUrl(uri.port, segments[0], uid, trackId).toString();
}
