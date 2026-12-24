import '../result.dart';
import 'punycode.dart';

/// Why an address typed by the user was refused. The UI maps each to a line
/// of text.
enum SourceAddressError {
  empty,

  /// No `scheme://` in front.
  missingScheme,

  /// A scheme other than `http` or `https`.
  unsupportedScheme,
  missingHost,

  /// Not a valid name, IPv4 or IPv6 address, or an international name that
  /// cannot be normalised.
  invalidHost,
  invalidPort,

  /// `user:password@host`: credentials belong in the account form.
  userInfo,
  query,
  fragment,

  /// Spaces, control characters or an otherwise unreadable address.
  malformed,
}

final _shape = RegExp(
  r'^([A-Za-z][A-Za-z0-9+.\-]*)://([^/?#]*)([^?#]*)(\?|#|$)',
);
final _label = RegExp(r'^[a-z0-9_]([a-z0-9_\-]*[a-z0-9_])?$');
final _digitsAndDots = RegExp(r'^[0-9.]+$');
final _ipv6 = RegExp(r'^[0-9a-f:.]+$');
final _unsafe = RegExp(r'[\x00-\x20\x7f]');

/// The base address of a user's source server: `http` or `https`, any host
/// (a name, `.local`, a LAN or CGNAT address, loopback, IPv6), an optional
/// port and an optional path. Never a query, a fragment or credentials.
///
/// Normalised so that the same server written two ways compares equal:
/// scheme and host in lower case, the default port dropped, no trailing `/`.
/// The path keeps its case.
final class SourceAddress {
  const SourceAddress._(this.scheme, this.host, this.port, this.path);

  /// `http` or `https`.
  final String scheme;

  /// Lower case; an IPv6 address without brackets; an international name in
  /// its `xn--` form.
  final String host;

  /// The port in use, the default one for the scheme when none was typed.
  final int port;

  /// Empty for the root, else starts with `/` and has no trailing `/`.
  final String path;

  bool get isHttps => scheme == 'https';

  bool get _isIpv6 => host.contains(':');

  int get _defaultPort => isHttps ? 443 : 80;

  /// `host:port`, the key that servers share limits under.
  String get hostKey => '${_isIpv6 ? '[$host]' : host}:$port';

  /// The address as a [Uri]; its path has no trailing `/`.
  Uri get uri => Uri(
    scheme: scheme,
    host: host,
    port: port == _defaultPort ? null : port,
    path: path,
  );

  /// The normalised text, safe to store and to compare.
  @override
  String toString() => uri.toString();

  @override
  bool operator ==(Object other) =>
      other is SourceAddress && other.toString() == toString();

  @override
  int get hashCode => toString().hashCode;

  /// Parses and normalises [input]; surrounding spaces are ignored.
  static Result<SourceAddress, SourceAddressError> parse(String input) {
    final text = input.trim();
    if (text.isEmpty) return const Err(SourceAddressError.empty);
    if (_unsafe.hasMatch(text)) return const Err(SourceAddressError.malformed);
    final match = _shape.firstMatch(text);
    if (match == null) {
      return Err(
        text.contains('://')
            ? SourceAddressError.malformed
            : SourceAddressError.missingScheme,
      );
    }
    final scheme = match.group(1)!.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return const Err(SourceAddressError.unsupportedScheme);
    }
    final rest = text.substring(match.end - match.group(4)!.length);
    if (rest.startsWith('?')) return const Err(SourceAddressError.query);
    if (rest.startsWith('#')) return const Err(SourceAddressError.fragment);
    final authority = match.group(2)!;
    if (authority.contains('@')) return const Err(SourceAddressError.userInfo);

    final hostAndPort = _splitAuthority(authority);
    if (hostAndPort == null) return const Err(SourceAddressError.malformed);
    final (rawHost, rawPort) = hostAndPort;
    if (rawHost.isEmpty) return const Err(SourceAddressError.missingHost);
    final defaultPort = scheme == 'https' ? 443 : 80;
    final port = rawPort == null ? defaultPort : _parsePort(rawPort);
    if (port == null) return const Err(SourceAddressError.invalidPort);
    final host = _normaliseHost(rawHost);
    if (host == null) return const Err(SourceAddressError.invalidHost);

    var path = match.group(3)!;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return Ok(SourceAddress._(scheme, host, port, path));
  }
}

/// Splits `host`, `host:port`, `[v6]` and `[v6]:port`; the host keeps its
/// brackets. Null when the brackets do not close or text trails them.
(String, String?)? _splitAuthority(String authority) {
  if (authority.startsWith('[')) {
    final close = authority.indexOf(']');
    if (close < 0) return null;
    final after = authority.substring(close + 1);
    if (after.isEmpty) return (authority, null);
    if (!after.startsWith(':')) return null;
    return (authority.substring(0, close + 1), after.substring(1));
  }
  final colon = authority.lastIndexOf(':');
  if (colon < 0) return (authority, null);
  return (authority.substring(0, colon), authority.substring(colon + 1));
}

/// 1 to 65535, digits only; an empty port (`host:`) is refused.
int? _parsePort(String text) {
  if (text.isEmpty) return null;
  if (!RegExp(r'^[0-9]{1,5}$').hasMatch(text)) return null;
  final port = int.parse(text);
  return port >= 1 && port <= 65535 ? port : null;
}

/// The host in canonical form, or null when it is not one. IPv6 comes back
/// without brackets.
String? _normaliseHost(String raw) {
  if (raw.startsWith('[')) {
    final inner = raw.substring(1, raw.length - 1).toLowerCase();
    if (!_ipv6.hasMatch(inner) || !inner.contains(':')) return null;
    // Uri parsing is the strict check for the address itself.
    try {
      Uri.parseIPv6Address(inner);
    } on FormatException {
      return null;
    }
    return inner;
  }
  var host = raw.toLowerCase();
  if (host.endsWith('.')) host = host.substring(0, host.length - 1);
  if (host.isEmpty || host.length > 253) return null;
  if (_digitsAndDots.hasMatch(host)) {
    try {
      Uri.parseIPv4Address(host);
    } on FormatException {
      return null;
    }
    return host;
  }
  final labels = <String>[];
  for (final label in host.split('.')) {
    var ascii = label;
    if (label.runes.any((c) => c > 0x7f)) {
      final encoded = punycodeEncode(label);
      if (encoded == null) return null;
      ascii = 'xn--$encoded';
    }
    if (ascii.length > 63 || !_label.hasMatch(ascii)) return null;
    labels.add(ascii);
  }
  final joined = labels.join('.');
  return joined.length > 253 ? null : joined;
}

/// The stored form of an `http` / `https` address.
Result<String, SourceAddressError> normalizeHttpRoot(String input) =>
    switch (SourceAddress.parse(input)) {
      Ok(:final value) => Ok(value.toString()),
      Err(:final error) => Err(error),
    };

/// Same scheme, host and port. False when either is not a valid address.
bool sameHttpServer(String rootA, String rootB) =>
    switch ((SourceAddress.parse(rootA), SourceAddress.parse(rootB))) {
      (Ok(value: final a), Ok(value: final b)) =>
        a.scheme == b.scheme && a.host == b.host && a.port == b.port,
      _ => false,
    };

/// The `host:port` key of [url] (default port filled in), the same text as
/// [SourceAddress.hostKey] for the same server.
String sourceHostKey(Uri url) {
  final host = url.host.toLowerCase();
  final port = url.hasPort ? url.port : (url.isScheme('https') ? 443 : 80);
  return '${host.contains(':') ? '[$host]' : host}:$port';
}
