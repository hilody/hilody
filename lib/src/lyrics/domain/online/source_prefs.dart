import '../../../plugins/domain/sources/source_prefs.dart';
import 'lyrics_source.dart';

export '../../../plugins/domain/sources/source_prefs.dart'
    show SourcePref, decodeSourcePrefs;

/// A new lyrics plugin starts on when it came from a repository and off when
/// the user installed it from a file or a link, until the user turns it on.
bool defaultSourceEnabled(LyricsSourceOrigin origin) =>
    origin == LyricsSourceOrigin.repo;

/// The sources in the user's order. [installed] are the live lyrics plugins in
/// install order, each with its default switch. Saved ids come first in the
/// saved order and with the saved switch; plugins that are not saved follow in
/// install order with their default; saved ids of removed plugins drop out.
List<LyricsSource> applySourcePrefs(
  List<SourcePref> saved,
  List<LyricsSource> installed,
) => orderBySourcePrefs(
  saved,
  installed,
  idOf: (s) => s.id,
  withSwitch: (s, on) => s.withEnabled(on),
);

/// The prefs that store [sources] as they are now (order and switches).
List<SourcePref> prefsOf(List<LyricsSource> sources) => [
  for (final s in sources) SourcePref(s.id, on: s.enabled),
];
