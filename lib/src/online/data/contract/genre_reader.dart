import '../../../plugins/domain/package/text_clean.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/genre_list.dart';
import '../../domain/contract/online_output_exception.dart';
import '../../domain/contract/read_notes.dart';
import '../../domain/contract/script_call.dart';
import 'output_json.dart';

final _color = RegExp(r'^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$');

/// Reads the output of `genre`: an array of `{title, input, group?, color?}`.
/// A `script` field is ignored: every entry runs `genre`. Throws
/// [OnlineOutputException] for any other shape or when no entry is usable.
GenreListRead readGenreListOutput(String json, DeclaredScripts scripts) {
  final data = decodeOutput(json);
  if (data is! List) {
    throw const OnlineOutputException('genre list must be an array');
  }
  final notes = ReadNotes();
  final groups = <String?, List<OnlineGenre>>{};
  var count = 0;
  var groupsOver = 0;
  final walk = data.length < maxGenres * maxRawWalk
      ? data.length
      : maxGenres * maxRawWalk;
  for (var i = 0; i < walk; i++) {
    final where = 'genre #${i + 1}';
    final raw = data[i];
    if (raw is! Map) {
      notes.add('$where: must be an object');
      continue;
    }
    final title = _text(raw['title'], maxGenreTitleRunes);
    final input = raw['input'];
    if (title == null ||
        input is! String ||
        input.isEmpty ||
        tokenBytes(input) > maxTokenBytes) {
      notes.add('$where: title or input is not valid');
      continue;
    }
    if (count >= maxGenres) {
      notes.add('$where: over the limit of $maxGenres');
      continue;
    }
    final group = _cut(raw['group'], maxGenreTitleRunes);
    if (!groups.containsKey(group) && groups.length >= maxGenreGroups) {
      groupsOver++;
      continue;
    }
    count++;
    (groups[group] ??= []).add(
      OnlineGenre(
        title: title,
        group: group,
        color: _readColor(raw['color']),
        call: ScriptCall(
          installId: scripts.installId,
          script: 'genre',
          input: input,
        ),
      ),
    );
  }
  if (groupsOver > 0) {
    notes.add('$groupsOver genres in groups over the limit of $maxGenreGroups');
  }
  if (walk < data.length) {
    notes.add('${data.length - walk} genre entries not read');
  }
  if (count == 0) throw const OnlineOutputException('genre list is empty');
  return GenreListRead(
    GenreList([
      for (final e in groups.entries)
        GenreGroup(title: e.key, genres: List.unmodifiable(e.value)),
    ]),
    notes.texts,
    notes.dropped,
  );
}

String? _text(Object? value, int max) {
  if (value is! String) return null;
  final text = cleanText(value);
  return text.isEmpty || text.runes.length > max ? null : text;
}

/// `#RGB` or `#RRGGBB` as 0xRRGGBB, else null.
int? _readColor(Object? value) {
  if (value is! String) return null;
  final m = _color.firstMatch(value);
  if (m == null) return null;
  var hex = m.group(1)!;
  if (hex.length == 3) hex = hex.split('').map((c) => '$c$c').join();
  return int.parse(hex, radix: 16);
}

/// Like [_text] but a longer value is cut to [max] code points.
String? _cut(Object? value, int max) {
  if (value is! String) return null;
  final text = String.fromCharCodes(cleanText(value).runes.take(max)).trim();
  return text.isEmpty ? null : text;
}
