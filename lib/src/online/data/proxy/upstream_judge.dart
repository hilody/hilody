import '../../../plugins/domain/net/plugin_fetch_rules.dart';
import '../../domain/contract/link_port.dart';

/// The install an upstream request is made for: what the judge needs and
/// the names a failure carries. An install's view supplies one.
class UpstreamSite {
  const UpstreamSite({
    required this.installId,
    required this.sourceName,
    required this.manifestHosts,
    required this.consentedHosts,
  });

  final String installId;
  final String sourceName;

  /// Hosts the manifest declares, and those the user consented to.
  final Set<String> manifestHosts;
  final Set<String> consentedHosts;

  @override
  String toString() => 'UpstreamSite';
}

/// The parsed [raw] URL when the install may request it, else null: it must
/// pass the plugin fetch rules (https, a declared and consented public name,
/// no port, no user info) and not spell a port at all, `:443` included
/// (Dart drops it when it parses, so the raw text is checked).
Uri? judgeUpstreamUrl(String raw, UpstreamSite site) {
  if (writesPort(raw)) return null;
  return _allowed(raw, site);
}

/// The target of a `Location` value resolved against [current], or null when
/// the install may not request it. A port written in an absolute (or
/// network-path) `Location` refuses it; a relative one has no authority.
Uri? judgeRedirectTarget(String location, Uri current, UpstreamSite site) {
  final parsed = Uri.tryParse(location.trim());
  if (parsed == null) return null;
  if (parsed.hasAuthority && writesPort(location.trim())) return null;
  return _allowed(current.resolveUri(parsed).toString(), site);
}

/// Judges an URL that was already parsed (a final URL kept from an earlier
/// chunk): Dart has dropped a default port from it, but it was judged when
/// it was first met.
Uri? judgeKnownUrl(Uri url, UpstreamSite site) =>
    _allowed(url.toString(), site);

Uri? _allowed(String raw, UpstreamSite site) {
  final verdict = judgePluginUrl(
    raw,
    manifestHosts: site.manifestHosts,
    consentedHosts: site.consentedHosts,
    userEndpoints: const {},
  );
  return verdict.verdict == PluginUrlVerdict.allowed ? verdict.uri : null;
}
