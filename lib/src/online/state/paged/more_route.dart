import '../../data/contract/card_reader.dart' show idProblem;
import '../../data/contract/output_json.dart' show tokenBytes;
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/online_card.dart' show OnlineCardKind;
import '../../domain/contract/declared_scripts.dart';
import 'paged_key.dart';

/// The call a "Trang có more" page carries in its route: the section's
/// `more` script and input, as the plugin sent them, plus what the page
/// needs before its first answer (title, grid hint, the artist whose page
/// opened it). Value equality; round-trips through [toQuery] /
/// [moreRouteOf].
final class MoreRoute {
  const MoreRoute({
    required this.script,
    required this.input,
    required this.title,
    this.grid = false,
    this.artists = false,
    this.ownArtist,
    this.owner,
  });

  /// The plugin's script name. Never a fixed script (see [moreRouteOf]).
  final DeclaredScript script;
  final String input;
  final String title;

  /// The section showed cards as a grid: the skeleton is a grid too.
  final bool grid;

  /// The cards of that grid were artists: the skeleton is round.
  final bool artists;

  /// Id of the artist whose page opened this one, or null.
  final String? ownArtist;

  /// The album, playlist or artist page that opened this one, by kind and
  /// name, only to name the queue it plays. Optional (an old link has none)
  /// and not part of the page's identity: [==], the list key and the cache
  /// ignore it.
  final ({OnlineCardKind kind, String name})? owner;

  Map<String, String> toQuery() => {
    'sc': script.key,
    'in': input,
    't': title,
    if (grid) 'g': artists ? 'a' : '1',
    'ar': ?ownArtist,
    if (owner case final o?) ...{'ok': o.kind.name, 'on': o.name},
  };

  @override
  bool operator ==(Object other) =>
      other is MoreRoute &&
      other.script == script &&
      other.input == input &&
      other.title == title &&
      other.grid == grid &&
      other.artists == artists &&
      other.ownArtist == ownArtist;

  @override
  int get hashCode =>
      Object.hash(MoreRoute, script, input, title, grid, artists, ownArtist);
}

/// The route [query] names, or null when it is malformed: the page then
/// leaves. `sc` must be a script name that is not one of the contract's own
/// scripts (`genre`, `stream`, `search`, ...), so a crafted link can never
/// run them; whether the install declares it is checked when the page loads.
MoreRoute? moreRouteOf(Map<String, String> query) {
  final sc = query['sc'];
  if (sc == null || !isScriptName(sc) || fixedStreamingScripts.contains(sc)) {
    return null;
  }
  final input = query['in'] ?? '';
  if (tokenBytes(input) > maxTokenBytes) return null;
  final title = query['t']?.trim();
  if (title == null ||
      title.isEmpty ||
      title.runes.length > maxSectionTitleRunes) {
    return null;
  }
  final g = query['g'];
  if (g != null && g != '1' && g != 'a') return null;
  final ar = query['ar'];
  if (ar != null && idProblem(ar) != null) return null;
  return MoreRoute(
    script: DeclaredScript(sc),
    input: input,
    title: title,
    grid: g != null,
    artists: g == 'a',
    ownArtist: ar,
    owner: _ownerOf(query['ok'], query['on']),
  );
}

/// The owner page named by the `ok` / `on` fields, or null when either is
/// missing or bad. The page still opens without it (a plain plugin name), so
/// a bad value is dropped, never an error. The name is a page title, so it
/// may have [maxTitleRunes] characters (a section title only
/// [maxSectionTitleRunes]); page titles are already cleaned of control
/// characters and trimmed, so the checks here only reject crafted links.
({OnlineCardKind kind, String name})? _ownerOf(String? ok, String? on) {
  final kind = switch (ok) {
    'album' => OnlineCardKind.album,
    'playlist' => OnlineCardKind.playlist,
    'artist' => OnlineCardKind.artist,
    _ => null,
  };
  final name = on?.trim();
  if (kind == null ||
      name == null ||
      name.isEmpty ||
      name.runes.length > maxTitleRunes ||
      name.runes.any((r) => r < 0x20 || r == 0x7f)) {
    return null;
  }
  return (kind: kind, name: name);
}
