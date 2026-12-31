import '../../../plugins/domain/net/plugin_fetch_rules.dart';

/// The install an upstream request is made for: the names a failure carries.
/// An install's view supplies one.
class UpstreamSite {
  const UpstreamSite({required this.installId, required this.sourceName});

  final String installId;
  final String sourceName;

  @override
  String toString() => 'UpstreamSite';
}

/// Whether an answer with these headers may not be stored.
bool forbidsStoring(List<(String, String)> headers) => headers.any(
  (h) =>
      h.$1 == 'cache-control' &&
      h.$2.split(',').any((d) => d.trim().toLowerCase() == 'no-store'),
);

/// Whether going from [from] to [to] leaves `https` for plain `http`. A
/// redirect or a playlist may not do that: it would let a server on the
/// internet steer the app into the home network.
bool downgrades(Uri from, Uri to) =>
    from.isScheme('https') && to.isScheme('http');

/// The target of a `Location` value resolved against [current], or null when
/// it may not be followed: see [judgeRequestUrl] and [downgrades]. What the
/// name resolves to is still checked when it is dialled.
Uri? judgeRedirectTarget(String location, Uri current) {
  final parsed = Uri.tryParse(location.trim());
  if (parsed == null) return null;
  final target = judgeRequestUrl(current.resolveUri(parsed).toString()).uri;
  if (target == null || downgrades(current, target)) return null;
  return target;
}
