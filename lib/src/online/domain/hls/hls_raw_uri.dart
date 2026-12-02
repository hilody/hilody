import 'hls_limits.dart';
import 'hls_refusal.dart';

/// URI references of a playlist, kept exactly as the playlist wrote them.
///
/// Dart's [Uri] rewrites percent-escapes while it parses (`%7e` → `~`, `%2f`
/// → `%2F`, `|` → `%7C`) and `HttpClient` sends that rewritten text, so a
/// signed URL whose signature covers the request text would get a 403. A
/// [RawHlsUri] answers `path`, `query` and `toString` with the original text,
/// which is what `HttpClient.openUrl` writes into the request line; every
/// other member comes from the parsed [Uri].

// scheme, authority, path, query, fragment (RFC 3986 appendix B).
final _parts = RegExp(
  r'^(?:([A-Za-z][A-Za-z0-9+.\-]*):)?(?://([^/?#]*))?([^?#]*)(?:\?([^#]*))?(#.*)?$',
);

// Printable ASCII except space, `"` `<` `>` `\` and the backtick. Anything else
// (controls, CR/LF, non-ASCII) is left to Dart's normalising parser, so a
// playlist can never put a raw control character into a request line.
final _safe = RegExp(r'^[\x21\x23-\x3B\x3D\x3F-\x5B\x5D-\x5F\x61-\x7E]+$');

/// Resolves [text] (absolute or relative) against [base] and keeps the text
/// as written. Empty or unparseable → `invalid`; longer than
/// [hlsMaxUriLength] → `tooLarge`.
Uri resolveRawHlsUri(Uri base, String text) {
  if (text.length > hlsMaxUriLength) {
    throw const HlsRefusal(HlsRefusalKind.tooLarge);
  }
  final Uri parsed;
  try {
    parsed = Uri.parse(text);
  } on FormatException {
    throw const HlsRefusal(HlsRefusalKind.invalid);
  }
  final String raw;
  if (parsed.hasScheme) {
    raw = text; // absolute: as written
  } else {
    final merged = _merge(base.toString(), text);
    if (merged == null) return base.resolveUri(parsed);
    raw = merged;
  }
  final Uri normalised;
  try {
    normalised = parsed.hasScheme ? parsed : Uri.parse(raw);
  } on FormatException {
    throw const HlsRefusal(HlsRefusalKind.invalid);
  }
  final match = _parts.firstMatch(raw);
  if (match == null || !_safe.hasMatch(raw) || !normalised.hasAuthority) {
    return normalised;
  }
  return RawHlsUri._(normalised, match.group(3)!, match.group(4));
}

/// RFC 3986 §5.2.2 on the raw strings; null when [base] has no authority.
String? _merge(String base, String ref) {
  final b = _parts.firstMatch(base);
  final r = _parts.firstMatch(ref);
  if (b == null || r == null || b.group(1) == null || b.group(2) == null) {
    return null;
  }
  final scheme = b.group(1)!;
  String? authority;
  String path;
  String? query;
  if (r.group(2) != null) {
    authority = r.group(2);
    path = _removeDots(r.group(3)!);
    query = r.group(4);
  } else {
    authority = b.group(2);
    final refPath = r.group(3)!;
    if (refPath.isEmpty) {
      path = b.group(3)!;
      query = r.group(4) ?? b.group(4);
    } else {
      if (refPath.startsWith('/')) {
        path = _removeDots(refPath);
      } else {
        final basePath = b.group(3)!;
        final cut = basePath.lastIndexOf('/');
        path = _removeDots(
          basePath.isEmpty
              ? '/$refPath'
              : basePath.substring(0, cut + 1) + refPath,
        );
      }
      query = r.group(4);
    }
  }
  return '$scheme://$authority$path${query == null ? '' : '?$query'}'
      '${r.group(5) ?? ''}';
}

/// `remove_dot_segments` of RFC 3986 §5.2.4.
String _removeDots(String path) {
  final out = <String>[];
  final segments = path.split('/');
  for (var i = 0; i < segments.length; i++) {
    final s = segments[i];
    final last = i == segments.length - 1;
    if (s == '.') {
      if (last) out.add('');
    } else if (s == '..') {
      if (out.length > 1) out.removeLast();
      if (last) out.add('');
    } else {
      out.add(s);
    }
  }
  return out.join('/');
}

/// A [Uri] whose `path` and `query` are the playlist's text. Scheme, host,
/// port, user info and fragment are the parsed (normalised) ones, so `==` and
/// `hashCode` agree with Dart's own `Uri` for the same location.
final class RawHlsUri implements Uri {
  RawHlsUri._(this._parsed, this.path, this._query);

  final Uri _parsed;
  final String? _query;

  @override
  final String path;
  @override
  String get query => _query ?? '';
  @override
  bool get hasQuery => _query != null;
  @override
  bool get hasEmptyPath => path.isEmpty;
  @override
  bool get hasAbsolutePath => path.startsWith('/');

  @override
  String toString() =>
      '${_parsed.scheme}://${_parsed.authority}$path'
      '${hasQuery ? '?$query' : ''}'
      '${_parsed.hasFragment ? '#${_parsed.fragment}' : ''}';

  /// Component-wise like Dart's `Uri`: equal to another [Uri] only when path
  /// and query (raw here) match too.
  @override
  bool operator ==(Object other) =>
      other is Uri &&
      scheme == other.scheme &&
      userInfo == other.userInfo &&
      host == other.host &&
      port == other.port &&
      path == other.path &&
      hasQuery == other.hasQuery &&
      query == other.query &&
      hasFragment == other.hasFragment &&
      fragment == other.fragment;
  @override
  int get hashCode => toString().hashCode;

  @override
  String get scheme => _parsed.scheme;
  @override
  String get authority => _parsed.authority;
  @override
  String get userInfo => _parsed.userInfo;
  @override
  String get host => _parsed.host;
  @override
  int get port => _parsed.port;
  @override
  String get fragment => _parsed.fragment;
  @override
  List<String> get pathSegments => _parsed.pathSegments;
  @override
  Map<String, String> get queryParameters => _parsed.queryParameters;
  @override
  Map<String, List<String>> get queryParametersAll =>
      _parsed.queryParametersAll;
  @override
  bool get isAbsolute => _parsed.isAbsolute;
  @override
  bool get hasScheme => _parsed.hasScheme;
  @override
  bool get hasAuthority => _parsed.hasAuthority;
  @override
  bool get hasPort => _parsed.hasPort;
  @override
  bool get hasFragment => _parsed.hasFragment;
  @override
  String get origin => _parsed.origin;
  @override
  bool isScheme(String scheme) => _parsed.isScheme(scheme);
  @override
  String toFilePath({bool? windows}) => _parsed.toFilePath(windows: windows);
  @override
  UriData? get data => _parsed.data;
  @override
  Uri removeFragment() => _parsed.hasFragment
      ? RawHlsUri._(_parsed.removeFragment(), path, _query)
      : this;
  @override
  Uri resolve(String reference) => _parsed.resolve(reference);
  @override
  Uri resolveUri(Uri reference) => _parsed.resolveUri(reference);
  @override
  Uri normalizePath() => _parsed.normalizePath();
  @override
  Uri replace({
    String? scheme,
    String? userInfo,
    String? host,
    int? port,
    String? path,
    Iterable<String>? pathSegments,
    String? query,
    Map<String, dynamic>? queryParameters,
    String? fragment,
  }) => _parsed.replace(
    scheme: scheme,
    userInfo: userInfo,
    host: host,
    port: port,
    path: path,
    pathSegments: pathSegments,
    query: query,
    queryParameters: queryParameters,
    fragment: fragment,
  );
}
