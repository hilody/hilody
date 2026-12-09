/// How many recently used streaming sources are remembered.
const recentSourcesCap = 8;

/// Reads the stored recent-source list: null is empty, a plain string (the
/// older single-id form) is a one-element list, a list of strings is kept
/// newest first without repeats and cut at [recentSourcesCap]. Anything else
/// throws [FormatException], so the setting falls back to empty.
List<String> decodeRecentSources(Object? json) {
  if (json == null) return const [];
  if (json is String) return List.unmodifiable([json]);
  if (json is List) {
    for (final e in json) {
      if (e is! String) throw FormatException('not a string: $e');
    }
    return _tidy(json.cast<String>());
  }
  throw FormatException('not a list of ids: $json');
}

/// The list after the user moved from [from] (the source just left, null when
/// unknown) to [to]: [to], then [from], then the rest, without repeats and cut
/// at [recentSourcesCap].
List<String> recentAfterPick(
  List<String> recent, {
  String? from,
  required String to,
}) => _tidy([to, ?from, ...recent]);

List<String> _tidy(Iterable<String> ids) =>
    List.unmodifiable(ids.toSet().take(recentSourcesCap));
