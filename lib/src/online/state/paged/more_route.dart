import '../../data/contract/card_reader.dart' show idProblem;
import '../../data/contract/output_json.dart' show tokenBytes;
import '../../domain/contract/contract_limits.dart';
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
    this.ownArtist,
  });

  /// The plugin's script name. Never a fixed script (see [moreRouteOf]).
  final DeclaredScript script;
  final String input;
  final String title;

  /// The section showed cards as a grid: the skeleton is a grid too.
  final bool grid;

  /// Id of the artist whose page opened this one, or null.
  final String? ownArtist;

  Map<String, String> toQuery() => {
    'sc': script.key,
    'in': input,
    't': title,
    if (grid) 'g': '1',
    'ar': ?ownArtist,
  };

  @override
  bool operator ==(Object other) =>
      other is MoreRoute &&
      other.script == script &&
      other.input == input &&
      other.title == title &&
      other.grid == grid &&
      other.ownArtist == ownArtist;

  @override
  int get hashCode =>
      Object.hash(MoreRoute, script, input, title, grid, ownArtist);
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
  if (g != null && g != '1') return null;
  final ar = query['ar'];
  if (ar != null && idProblem(ar) != null) return null;
  return MoreRoute(
    script: DeclaredScript(sc),
    input: input,
    title: title,
    grid: g == '1',
    ownArtist: ar,
  );
}
