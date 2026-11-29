/// Headers kept once a hop leaves the host the plugin chose.
const _crossHostKept = {'user-agent', 'accept', 'accept-language'};

/// The headers of one upstream request: the answer's [pluginHeaders] (already
/// filtered, no `range`), a closed `range: bytes=from-to` and
/// `accept-encoding: identity`. With [crossHost] only the allow-list of
/// [_crossHostKept] survives, so plugin keys never reach a host the plugin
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
