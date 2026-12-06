import '../../../library/domain/scan/artist_split.dart';

// Matching-only separators on top of the user's rules: `,`, ` & ` and
// ` và `; ` x ` only after those, so `Lil Nas X & Billy Ray Cyrus` keeps
// `Lil Nas X` whole while `Skrillex x Diplo` gives both.
final _extra = RegExp(r'\s*,\s*|\s+&\s+|\s+và\s+', caseSensitive: false);
final _times = RegExp(r'\s+x\s+', caseSensitive: false);
final _controls = RegExp(r'[\x00-\x1F\x7F]');
final _bracketedFeat = RegExp(
  r'\s*[(\[]\s*(?:featuring|feat\.?|ft\.?)\s+([^)\]]*)[)\]]',
  caseSensitive: false,
);

/// The artist names in [value] as lyrics matching sees them: the user's
/// [rules] (kept-whole names masked first, so they are never cut by any
/// separator below), then `,`, ` & `, ` và ` and ` x `. The same cut for the
/// library tag and for a plugin's artist string. Matching only: the library
/// splits and shows artists by [rules] alone.
List<String> matchArtistNames(String value, {ArtistSplitRules? rules}) {
  final active = rules ?? ArtistSplitRules.defaults;
  final (masked, kept) = active.mask(value.replaceAll(_controls, ' '));
  final text = masked.replaceAllMapped(_bracketedFeat, (m) => '\u0000${m[1]}');
  return [
    for (final part in text.split('\u0000'))
      for (final piece in active.splitPlain(part))
        for (final chunk in piece.split(_extra))
          for (final name in chunk.split(_times))
            if (ArtistSplitRules.unmask(name, kept).trim() case final n
                when n.isNotEmpty)
              n,
  ];
}
