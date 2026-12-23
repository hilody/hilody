/// What a chosen lookup result would change in the edit screen's draft. The
/// filled values go in as typed ones, so nothing is written until Save.
library;

import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../../../foundation/path/posix_path.dart';
import '../scan/artist_split.dart';
import '../tags/tag_editor.dart';
import '../tags/track_edit_op.dart';
import '../tags/track_edits.dart';
import 'song_candidate.dart';
import 'song_match.dart';

/// One field of a row: what it shows now and what it would get.
class SongFillCell {
  const SongFillCell(this.field, this.from, this.to, {this.splitInto});

  final TrackEditField field;
  final String from;

  /// Null clears the field.
  final String? to;

  /// The names [to] saves as, when two or more.
  final List<String>? splitInto;
}

/// One tick box. A number and its total share a row.
class SongFillRow {
  const SongFillRow(this.cells, {this.ticked = false});

  final List<SongFillCell> cells;

  /// Ticked when the screen opens.
  final bool ticked;
}

/// How the album part of the screen looks.
enum SongAlbumMode {
  /// The source has no release.
  none,

  /// No release is chosen yet: "choose an album".
  choose,

  /// The song's own album: each row has its own box.
  sameAlbum,

  /// Another or a first album, picked by the user: all rows share one box,
  /// which starts ticked.
  wholeGroup,
}

class SongFill {
  const SongFill({
    required this.rows,
    required this.albumMode,
    this.albumRows = const [],
    this.releases = const [],
    this.release,
    this.unchanged = 0,
  });

  /// Title first, then artist.
  final List<SongFillRow> rows;
  final SongAlbumMode albumMode;
  final List<SongFillRow> albumRows;

  /// The releases to choose from, in the order to list them.
  final List<SongRelease> releases;

  /// The release [albumRows] come from.
  final SongRelease? release;

  /// Fields the source agrees with.
  final int unchanged;
}

String _shown(TagDraft draft, TrackEditField f) => draft.shown(f) ?? '';

/// The value as the screen opened and as drafted, without blanks.
List<String> _held(TagDraft draft, TrackEditField f) => [
  for (final v in {draft.songs.single.value(f), _shown(draft, f)})
    if (v.trim().isNotEmpty) v,
];

/// The song's albums, for [rankSongMatches].
List<String> songAlbums(TagDraft draft) => _held(draft, TrackEditField.album);

/// Empty and never touched: neither typed, nor taken back, nor edited before.
bool _untouched(TagDraft draft, TrackEditField f) =>
    !draft.changed(f) && !draft.songs.single.saved.containsKey(f);

/// Whether the title shown is only the file name.
bool songTitleIsFileName(TagDraft draft) {
  final song = draft.songs.single;
  return _untouched(draft, TrackEditField.title) &&
      !noFileNameKinds.contains(song.sourceKind) &&
      song.value(TrackEditField.title) == fileStemOf(song.locator);
}

final _letter = RegExp(r'\p{L}', unicode: true);
final _latin = RegExp(r'\p{Script=Latin}', unicode: true);
// The long vowel marks are "Common" script but only Japanese text has them.
final _hanKana = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ーｰ]',
  unicode: true,
);
final _hangul = RegExp(r'\p{Script=Hangul}', unicode: true);

Set<int> _scripts(String text) => {
  for (final m in _letter.allMatches(text))
    _latin.hasMatch(m[0]!)
        ? 0
        : _hanKana.hasMatch(m[0]!)
        ? 1
        : _hangul.hasMatch(m[0]!)
        ? 2
        : 3,
};

bool _sameScripts(String a, String b) {
  final x = _scripts(a);
  final y = _scripts(b);
  return x.length == y.length && x.containsAll(y);
}

/// Whether [release] is the album every one of [albums] and [albumArtists]
/// names. Album artists the source sent unusable are not compared.
bool _isAlbum(
  SongRelease release,
  List<String> albums,
  List<String> albumArtists,
  ArtistSplitRules? rules,
) {
  if (!albums.every((a) => songAlbumKey(a) == songAlbumKey(release.album))) {
    return false;
  }
  // A source that names none says nothing about them.
  if (release.albumArtists.isEmpty ||
      release.wrong.contains(TrackEditField.albumArtist)) {
    return true;
  }
  final theirs = songArtistKeys([release.albumArtists.join('; ')], rules);
  return albumArtists.every((a) {
    final mine = songArtistKeys([a], rules);
    return mine.length == theirs.length && mine.containsAll(theirs);
  });
}

/// Whether [release] is the album the song already has: it agrees with
/// everything the song holds. Never for a song without an album.
bool _isSameAlbum(
  TagDraft draft,
  SongRelease release,
  ArtistSplitRules? rules,
) {
  final albums = _held(draft, TrackEditField.album);
  final artists = _held(draft, TrackEditField.albumArtist);
  return albums.isNotEmpty && _isAlbum(release, albums, artists, rules);
}

/// The releases in the order to list them: the song's album name first, then
/// the plugin's order, compilations last.
List<SongRelease> _ordered(TagDraft draft, List<SongRelease> releases) {
  final albums = {
    for (final a in _held(draft, TrackEditField.album)) songAlbumKey(a),
  };
  int rank(SongRelease r) =>
      albums.contains(songAlbumKey(r.album)) ? 0 : (r.compilation ? 2 : 1);
  return [
    for (var want = 0; want < 3; want++)
      for (final r in releases)
        if (rank(r) == want) r,
  ];
}

/// The rows of the compare screen for [match]. [release] is the one the user
/// picked; without it, the only release of the song's own album is shown.
/// Only one song can be filled.
SongFill buildSongFill(
  TagDraft draft, {
  required SongMatch match,
  required SongQuery query,
  SongRelease? release,
  ArtistSplitRules? rules,
  bool oneTap = false,
}) {
  assert(!draft.multi, 'one song at a time');
  final candidate = match.candidate;
  var unchanged = 0;

  // [counted] is off for a value that is not the source's.
  SongFillCell? cell(
    TrackEditField f,
    String? to, {
    bool names = false,
    bool counted = true,
  }) {
    final from = _shown(draft, f);
    // A file may hold decomposed accents: the same text.
    if (to == null
        ? from.isEmpty
        : TagDraft.same(f, unorm.nfc(from), unorm.nfc(to))) {
      if (to != null && counted) unchanged++;
      return null;
    }
    final split = names && to != null ? splitArtists([to], rules: rules) : null;
    return SongFillCell(
      f,
      from,
      to,
      splitInto: split != null && split.length > 1 ? split : null,
    );
  }

  // With one tap the user judged the result; only the field's rule is left.
  final preTick =
      oneTap ||
      mayPreTick(
        match,
        query: query,
        songTitles: _held(draft, TrackEditField.title),
        songArtists: _held(draft, TrackEditField.artist),
        rules: rules,
      );
  bool empty(TrackEditField f) =>
      _shown(draft, f).trim().isEmpty &&
      draft.songs.single.value(f).trim().isEmpty &&
      _untouched(draft, f);
  final hasAlbum = _held(draft, TrackEditField.album).isNotEmpty;
  // Without an album artist the artist decides which album the song is in.
  final artistMovesAlbum =
      hasAlbum &&
      (draft.songs.single.value(TrackEditField.albumArtist).trim().isEmpty ||
          _shown(draft, TrackEditField.albumArtist).trim().isEmpty);

  final title = cell(TrackEditField.title, candidate.title);
  final artist = cell(
    TrackEditField.artist,
    candidate.artists.join('; '),
    names: true,
  );
  final rows = [
    if (title != null)
      SongFillRow(
        [title],
        ticked:
            preTick &&
            (empty(TrackEditField.title) ||
                (songTitleIsFileName(draft) &&
                    _sameScripts(title.from, candidate.title))),
      ),
    if (artist != null)
      SongFillRow(
        [artist],
        ticked:
            preTick &&
            empty(TrackEditField.artist) &&
            (oneTap || !artistMovesAlbum),
      ),
  ];

  final releases = _ordered(draft, candidate.releases);
  var chosen = release;
  if (chosen == null) {
    final own = [
      for (final r in releases)
        if (_isSameAlbum(draft, r, rules)) r,
    ];
    if (own.length == 1) chosen = own.single;
  }
  if (chosen == null) {
    return SongFill(
      rows: rows,
      albumMode: releases.isEmpty ? SongAlbumMode.none : SongAlbumMode.choose,
      releases: releases,
      unchanged: unchanged,
    );
  }

  final same = _isSameAlbum(draft, chosen, rules);
  final group = !same;
  final opened = draft.songs.single;
  final openedAlbum = opened.value(TrackEditField.album);
  final openedArtist = opened.value(TrackEditField.albumArtist);
  final otherAlbum =
      openedAlbum.trim().isNotEmpty &&
      !_isAlbum(
        chosen,
        [openedAlbum],
        [if (openedArtist.trim().isNotEmpty) openedArtist],
        rules,
      );
  // What the song opened with, which undoes an earlier fill; a song without
  // any album keeps its value.
  String? restored(TrackEditField f) {
    final value = hasAlbum ? opened.value(f) : _shown(draft, f);
    return value.isEmpty ? null : value;
  }

  // Where a field the source knows nothing about goes: another album's values
  // do not carry over.
  String? fallback(TrackEditField f) => otherAlbum ? null : restored(f);

  final albumRows = <SongFillRow>[];
  void add(List<SongFillCell?> cells) {
    final changed = cells.nonNulls.toList();
    if (changed.isNotEmpty) {
      albumRows.add(SongFillRow(changed, ticked: group || oneTap));
    }
  }

  void absent(List<TrackEditField> fields) {
    // With one tap the whole album set comes from one source, so what an
    // earlier fill left on the same album goes back too.
    if (!group && !oneTap) return;
    // An unusable value never clears, not even another album's.
    final back = chosen!.wrong.contains(fields.first) ? restored : fallback;
    add([for (final f in fields) cell(f, back(f), counted: false)]);
  }

  void single(TrackEditField f, String? to, {bool names = false}) {
    if (to == null) {
      absent([f]);
    } else {
      add([cell(f, to, names: names)]);
    }
  }

  void pair(
    TrackEditField noField,
    TrackEditField totalField,
    int? no,
    int? total,
  ) {
    if (no == null) {
      absent([noField, totalField]);
      return;
    }
    // A number without a total keeps the old one, unless it belongs to another
    // album or no longer fits (Save would refuse).
    var to = total?.toString();
    if (total == null) {
      final old = group ? fallback(totalField) : _shown(draft, totalField);
      final n = int.tryParse(old?.trim() ?? '');
      if (n != null && no <= n) to = old;
    }
    add([cell(noField, '$no'), cell(totalField, to, counted: total != null)]);
  }

  single(TrackEditField.album, chosen.album);
  single(
    TrackEditField.albumArtist,
    chosen.albumArtists.isEmpty ? null : chosen.albumArtists.join('; '),
    names: true,
  );
  single(TrackEditField.releaseDate, chosen.date);
  pair(
    TrackEditField.trackNo,
    TrackEditField.trackTotal,
    chosen.trackNo,
    chosen.trackTotal,
  );
  pair(
    TrackEditField.discNo,
    TrackEditField.discTotal,
    chosen.discNo,
    chosen.discTotal,
  );

  return SongFill(
    rows: rows,
    albumMode: same ? SongAlbumMode.sameAlbum : SongAlbumMode.wholeGroup,
    albumRows: albumRows,
    releases: releases,
    release: chosen,
    unchanged: unchanged,
  );
}

/// What one tap on a result fills: the whole album set of [release], and the
/// title and artist only where the song has none (or the title is the file
/// name, in the same script).
List<SongFillRow> songFillRows(
  TagDraft draft, {
  required SongMatch match,
  required SongQuery query,
  SongRelease? release,
  ArtistSplitRules? rules,
}) {
  final fill = buildSongFill(
    draft,
    match: match,
    query: query,
    release: release,
    rules: rules,
    oneTap: true,
  );
  return [...fill.rows.where((r) => r.ticked), ...fill.albumRows];
}

/// [applySongFill] that returns how to take it back: each filled field goes to
/// what the draft held before, unless it was changed again since.
void Function() fillSong(TagDraft draft, Iterable<SongFillRow> rows) {
  final fields = {
    for (final row in rows)
      for (final cell in row.cells) cell.field,
  };
  final before = draft.snapshot(fields);
  applySongFill(draft, rows);
  final after = draft.snapshot(fields);
  return () => draft.restore(before, unlessChangedSince: after);
}

/// Puts the chosen [rows] into [draft], as if typed by hand.
void applySongFill(TagDraft draft, Iterable<SongFillRow> rows) {
  for (final row in rows) {
    for (final cell in row.cells) {
      draft.type(cell.field, cell.to ?? '', picked: true);
    }
  }
}
