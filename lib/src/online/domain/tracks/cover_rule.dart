import '../../../plugins/domain/contract/shared_limits.dart';
import '../../../plugins/domain/net/link_port.dart';
import '../../../plugins/domain/package/host_rules.dart';

/// Query parameter names (lower case) that carry a credential or a signature.
/// A link with one of them is never stored.
const coverSecretParams = {
  't',
  's',
  'p',
  'u',
  'token',
  'key',
  'sig',
  'signature',
  'sign',
  'auth',
  'apikey',
  'api_key',
  'access_token',
  'password',
  'x-amz-signature',
  'x-amz-credential',
  'x-amz-security-token',
  'x-goog-signature',
  'key-pair-id',
  'policy',
  'hdnts',
  'hmac',
};

/// A parameter name holding one of these carries a credential too
/// (`X-Plex-Token`, `X-Emby-Token`, `auth_token`).
const _secretNameParts = [
  'token',
  'auth',
  'secret',
  'session',
  'signature',
  'pass',
  'credential',
];

bool _isSecretName(String name) {
  final lower = name.toLowerCase();
  return coverSecretParams.contains(lower) ||
      lower == 'jwt' ||
      lower == 'sid' ||
      lower.endsWith('key') ||
      _secretNameParts.any(lower.contains);
}

/// The hosts among the settings the user typed: of a value that is a URL, or
/// of the value read as `host[:port]`. Lower case, without a trailing dot.
Set<String> typedHostsOf(Iterable<String> typed) => {
  for (final value in typed) ?_typedHost(value.trim()),
};

String? _typedHost(String value) {
  final isUrl = value.contains('://');
  final uri = Uri.tryParse(isUrl ? value : '//$value');
  // A bare `name@host` is a user name or an e-mail address, not a server.
  if (uri == null || (!isUrl && uri.userInfo.isNotEmpty)) return null;
  var host = uri.host;
  if (host.endsWith('.')) host = host.substring(0, host.length - 1);
  return host.isEmpty ? null : host;
}

/// [url] when it may be kept in a stored row, else null.
///
/// Kept only when the link is `https` to a public host name (no IP address,
/// no local name) that the user did not type ([typedHosts], a home server
/// stays out of the song table), writes no port and no fragment, and carries
/// no credential: no query parameter whose name says so (see
/// [coverSecretParams]) and no query value or path segment equal to a
/// non-empty value of the plugin's settings or storage ([configValues]).
String? persistableCoverUrl(
  String? url, {
  required Set<String> typedHosts,
  required Iterable<String> configValues,
}) {
  if (url == null || url.length > maxPluginUrlChars) return null;
  if (writesPort(url) || url.contains('#')) return null;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !uri.isScheme('https') ||
      uri.userInfo.isNotEmpty ||
      routableHostProblem(uri.host) != null ||
      typedHosts.contains(uri.host)) {
    return null;
  }
  final secrets = {
    for (final v in configValues)
      if (v.isNotEmpty) v,
  };
  try {
    for (final entry in uri.queryParametersAll.entries) {
      if (_isSecretName(entry.key)) return null;
      if (entry.value.any(secrets.contains)) return null;
    }
    if (uri.pathSegments.any(secrets.contains)) return null;
  } on FormatException {
    // A bad percent escape (`%FF`) cannot be checked: the link is not kept.
    return null;
  }
  return url;
}
