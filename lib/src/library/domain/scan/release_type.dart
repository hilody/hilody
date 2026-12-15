const _primaryTypes = {'album', 'single', 'ep', 'broadcast', 'other'};

const _secondaryTypes = {'compilation', 'live', 'soundtrack', 'remix'};

final _separator = RegExp(r'[/;,]');

/// Normalizes raw release type tag values into a single canonical label.
///
/// Splits each entry on `/`, `;`, and `,` (Picard ID3v2.3 writes
/// `album/compilation`). Secondary types (`compilation`, `live`, `soundtrack`,
/// `remix`) override the primary only when the primary is `album` or absent;
/// a remixed single stays `single`. Unrecognized non-empty values map to
/// `other`; empty input maps to `null`.
String? normalizeReleaseType(List<String> raw) {
  String? primary;
  String? secondary;
  var hasToken = false;

  for (final entry in raw) {
    for (final part in entry.split(_separator)) {
      final token = part.trim().toLowerCase();
      if (token.isEmpty) continue;
      hasToken = true;
      if (primary == null && _primaryTypes.contains(token)) {
        primary = token;
      } else if (secondary == null && _secondaryTypes.contains(token)) {
        secondary = token;
      }
    }
  }

  if (!hasToken) return null;
  if (secondary != null && (primary == null || primary == 'album')) {
    return secondary;
  }
  return primary ?? 'other';
}
