final _hostChars = RegExp(r'^[a-z0-9.-]+$');
final _digits = RegExp(r'^\d+$');
final _alphaStart = RegExp(r'^[a-z]');

const _localSuffixes = [
  '.localhost',
  '.local',
  '.internal',
  '.lan',
  '.home.arpa',
  '.localdomain',
  '.invalid',
  '.example',
  '.onion',
  '.corp',
  '.home',
  '.intranet',
];

/// Why [host] may not be a plugin's web page or cover host, or null when it
/// may. Only a public DNS name passes: no scheme, port or path, no IP literal,
/// no single-label or local name. A public name may still resolve to a private
/// address: resolved addresses are checked when a request is made.
String? publicHostProblem(String host) =>
    host.endsWith('.test') ? 'local name' : routableHostProblem(host);

/// [publicHostProblem] for a host met while loading (a redirect target)
/// instead of written down. Only the reserved `.test` zone differs: it is let
/// through, as it never resolves outside a test.
String? routableHostProblem(String host) {
  if (!_hostChars.hasMatch(host)) return 'not a plain host name';
  final labels = host.split('.');
  if (host.length > 253) return 'host name too long';
  if (labels.length < 2) return 'single-label host';
  if (labels.any((l) => l.length > 63)) return 'label too long';
  if (labels.any((l) => l.isEmpty || l.startsWith('-') || l.endsWith('-'))) {
    return 'malformed label';
  }
  if (_digits.hasMatch(labels.last)) return 'IP address';
  // Top-level domains are alphabetic (or `xn--`): this refuses numeric
  // spellings a resolver may read as an address, such as `127.0.0.0x1`.
  if (!_alphaStart.hasMatch(labels.last)) return 'numeric top label';
  if (_localSuffixes.any(host.endsWith)) return 'local name';
  return null;
}
