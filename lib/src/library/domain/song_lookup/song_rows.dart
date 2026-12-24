/// The results of several sources as one list: one row per recording in one
/// release, the same one from two sources merged.
library;

import '../scan/artist_split.dart';
import 'song_candidate.dart';
import 'song_match.dart';

/// The releases one recording of one source may list beside other sources.
const maxSongRowsPerRecording = 5;

const _sameLengthMs = 3000;

/// In the order shown.
enum SongRowGroup { main, otherVersion, other }

SongRowGroup songRowGroup(SongMatch match) =>
    match.level == SongMatchLevel.other
    ? SongRowGroup.other
    : match.reasons.contains(SongMatchReason.otherVersion) ||
          match.reasons.contains(SongMatchReason.durationOff)
    ? SongRowGroup.otherVersion
    : SongRowGroup.main;

/// What one source says about a row. [match] and [release] are what
/// `songFillCells` takes.
class SongRowEntry {
  const SongRowEntry(this.sourceId, this.match, this.release);

  final String sourceId;
  final SongMatch match;
  final SongRelease? release;
}

/// The picture of one result, never filled into the song: a recording on one
/// release at most shows its own, else the album's; on several, each row shows
/// its album's, else the recording's.
String? songArtworkUrl(SongCandidate c, SongRelease? release) =>
    c.releases.length > 1
    ? release?.artworkUrl ?? c.artworkUrl
    : c.artworkUrl ?? release?.artworkUrl;

class SongRow {
  SongRow._(this.group, SongRowEntry first, {this.more = false})
    : _entries = [first];

  /// That of the source that brought the row, so it never moves.
  final SongRowGroup group;

  /// Arrived after rows were already shown, so it goes below all of them.
  final bool more;
  final List<SongRowEntry> _entries;
  var _shown = false;

  /// One per source. The first is what the row shows and fills: the first in
  /// the user's order among those of the call that made the row. Later ones
  /// never take its place.
  List<SongRowEntry> get entries => List.unmodifiable(_entries);

  /// The first picture among [entries], with the source that gave it: only
  /// that install may download it.
  ({String sourceId, String url})? get artwork {
    for (final e in _entries) {
      if (songArtworkUrl(e.match.candidate, e.release) case final url?) {
        return (sourceId: e.sourceId, url: url);
      }
    }
    return null;
  }
}

/// Group, title, artists, album and version note.
typedef _Key = (SongRowGroup, String, String, String, String);

typedef _Sortable = ({SongRowEntry entry, int key});

// Above any count of sources, candidates or releases.
const _span = 1 << 16;

/// Filled as the sources answer; rows already there keep their places.
class SongResults {
  SongResults({
    required this.query,
    required this.sourceOrder,
    this.albums = const [],
    this.durationMs,
    this.rules,
  });

  final SongQuery query;

  /// Every source id, the switched off ones included, in the user's order.
  final List<String> sourceOrder;

  /// The song's album names, see `songAlbums`.
  final List<String> albums;
  final int? durationMs;
  final ArtistSplitRules? rules;

  final _rows = <SongRow>[];
  // Rows by what must be equal to merge, so only lengths and numbers are left
  // to compare.
  final _alike = <_Key, List<SongRow>>{};
  final _bySource = <String, List<SongRowEntry>>{};

  /// Every source together: by group, then the late rows as they arrived.
  List<SongRow> get rows => [
    for (final group in SongRowGroup.values)
      ..._rows.where((r) => !r.more && r.group == group),
    ..._rows.where((r) => r.more),
  ];

  /// One source alone, with all its releases.
  List<SongRow> of(String sourceId) => [
    for (final entry in _bySource[sourceId] ?? const <SongRowEntry>[])
      SongRow._(songRowGroup(entry.match), entry),
  ];

  int _order(String sourceId) {
    final at = sourceOrder.indexOf(sourceId);
    return at < 0 ? sourceOrder.length : at;
  }

  /// Adds the answers that arrived; give those that are shown together in one
  /// call so they are sorted together. The rows of a call are taken as shown
  /// when it returns: later calls move and change none of them. A source
  /// already added is ignored.
  void add(Map<String, List<SongCandidate>> answers) {
    final own = {for (final a in albums) songAlbumKey(a)};
    final batch = <_Sortable>[];
    for (final MapEntry(key: id, value: candidates) in answers.entries) {
      if (_bySource.containsKey(id)) continue;
      final matches = rankSongMatches(
        query: query,
        candidates: candidates,
        albums: albums,
        durationMs: durationMs,
        rules: rules,
      );
      final mine = <_Sortable>[
        for (final (at, match) in matches.indexed)
          for (final (n, release) in _releases(match.candidate).indexed)
            (
              entry: SongRowEntry(id, match, release),
              key: _sortKey(
                songRowGroup(match).index,
                own.isNotEmpty &&
                        release != null &&
                        own.contains(songAlbumKey(release.album))
                    ? 0
                    : (release?.compilation ?? false ? 2 : 1),
                _order(id),
                at,
                n,
              ),
            ),
      ]..sort(_compare);
      _bySource[id] = [for (final s in mine) s.entry];
      batch.addAll(mine);
    }
    batch.sort(_compare);
    final more = _rows.isNotEmpty;
    final listed = <(String, String), int>{};
    final songs = Map<SongCandidate, (String, String, String)>.identity();
    for (final (:entry, key: _) in batch) {
      final recording = (entry.sourceId, entry.match.candidate.id);
      final count = listed[recording] ?? 0;
      if (count >= maxSongRowsPerRecording) continue;
      listed[recording] = count + 1;
      final c = entry.match.candidate;
      final (title, artists, version) = songs[c] ??= (
        songExactKey(c.title),
        (songArtistKeys(c.artists, rules).toList()..sort()).join('\n'),
        songExactKey(c.version),
      );
      _merge(entry, (
        songRowGroup(entry.match),
        title,
        artists,
        // No release has no album name, a release always has one.
        songAlbumKey(entry.release?.album ?? ''),
        version,
      ), more: more);
    }
    for (final row in _rows) {
      row._shown = true;
    }
  }

  static List<SongRelease?> _releases(SongCandidate c) =>
      c.releases.isEmpty ? const [null] : c.releases;

  // One number, as thousands are sorted on the UI thread.
  static int _sortKey(int group, int album, int source, int at, int n) =>
      (((group * 3 + album) * _span + source) * _span + at) * _span + n;

  static int _compare(_Sortable a, _Sortable b) => a.key - b.key;

  void _merge(SongRowEntry entry, _Key key, {required bool more}) {
    final rows = _alike.putIfAbsent(key, () => []);
    for (final row in rows) {
      if (row._entries.any((e) => e.sourceId == entry.sourceId)) continue;
      // Against all of them: lengths must not drift along a chain.
      if (!row._entries.every((e) => _sameTake(e, entry))) continue;
      final order = _order(entry.sourceId);
      final at = row._entries.indexWhere(
        (e) => _order(e.sourceId) > order,
        row._shown ? 1 : 0,
      );
      row._entries.insert(at < 0 ? row._entries.length : at, entry);
      return;
    }
    final row = SongRow._(key.$1, entry, more: more);
    rows.add(row);
    _rows.add(row);
  }

  static bool _sameTake(SongRowEntry a, SongRowEntry b) {
    final x = a.match.candidate.durationMs;
    final y = b.match.candidate.durationMs;
    final trackA = a.release?.trackNo;
    final trackB = b.release?.trackNo;
    return (x == null || y == null || (x - y).abs() <= _sameLengthMs) &&
        (trackA == null || trackB == null || trackA == trackB);
  }
}
