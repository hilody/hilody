import '../../../plugins/domain/contract/shared_limits.dart';
import '../../../plugins/domain/net/link_port.dart';
import '../../../plugins/domain/net/plugin_fetch_rules.dart';

/// A pasted link after the shape check, bound to the install it is for.
/// [normalized] is both the string checked and the string sent.
class CheckedLink {
  const CheckedLink._(this.installId, this.normalized);

  final String installId;
  final String normalized;

  @override
  String toString() => 'CheckedLink($installId)';
}

// A browser reads a host whose last label is a number (`127.1`, `0x7f.1`)
// as an IPv4 address.
final _numericLast = RegExp(r'^(0x[0-9a-f]*|[0-9]+)$', caseSensitive: false);
final _control = RegExp(r'\p{Cc}', unicode: true);

/// The link in [text] for the install [installId], or null when it is not a
/// public `https` (or `http`, rewritten) link. Never throws for user text.
///
/// Narrower than what a plugin may fetch: a link the user pasted or is looking
/// at must be a public `https` page, no port, no IP address, no local name.
/// The plugin's own link pattern decides whether it takes the link.
CheckedLink? checkPastedLink(String installId, String text) {
  try {
    // A browser reads `\` as `/`; do it before checking so the string
    // checked is the string sent.
    final trimmed = text.trim().replaceAll(r'\', '/');
    if (trimmed.isEmpty ||
        trimmed.length > maxPluginUrlChars ||
        _control.hasMatch(trimmed)) {
      return null;
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;
    var candidate = trimmed;
    if (parsed.scheme == 'http') {
      candidate = 'https${trimmed.substring(4)}';
    } else if (parsed.scheme != 'https') {
      return null;
    }
    final uri = Uri.tryParse(candidate);
    if (uri == null || !uri.hasAuthority || writesPort(candidate)) return null;
    final out = publicHttpsUrl(candidate)?.removeFragment();
    if (_numericLast.hasMatch(uri.host.split('.').last)) return null;
    if (out == null) return null;
    final normalized = out.toString();
    if (Uri.tryParse(normalized)?.host != uri.host) return null;
    return CheckedLink._(installId, normalized);
  } on Object {
    return null;
  }
}
