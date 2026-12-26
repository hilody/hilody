/// Headers kept once a hop leaves the origin the plugin chose.
const _crossHostKept = {'user-agent', 'accept', 'accept-language'};

/// [pluginHeaders] cut to what may go to another origin than the plugin's.
Map<String, String> crossOriginHeaders(Map<String, String> pluginHeaders) => {
  for (final MapEntry(key: name, value: value) in pluginHeaders.entries)
    if (_crossHostKept.contains(name.toLowerCase())) name: value,
};

/// The headers of one upstream request: the answer's [pluginHeaders] (already
/// filtered, no `range`), a closed `range: bytes=from-to` and
/// `accept-encoding: identity`. With [crossHost] only the allow-list of
/// [_crossHostKept] survives, so plugin keys never reach an origin the plugin
/// did not name.
Map<String, String> requestHeadersFor(
  Map<String, String> pluginHeaders,
  ({int start, int end}) range, {
  required bool crossHost,
}) {
  final out = <String, String>{};
  for (final MapEntry(key: name, value: value) in pluginHeaders.entries) {
    final lower = name.toLowerCase();
    if (lower == 'range' || lower == 'if-range') continue;
    if (crossHost && !_crossHostKept.contains(lower)) continue;
    out[lower] = value;
  }
  out['range'] = 'bytes=${range.start}-${range.end}';
  out['accept-encoding'] = 'identity';
  return out;
}
