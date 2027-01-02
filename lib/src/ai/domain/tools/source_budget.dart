import 'dart:convert';

import 'source_port.dart';
import 'tool_rows.dart';

/// Worst-case 18-digit track id string used when pre-budgeting rows before
/// inserting songs into the database.
const String worstCaseTrackIdPlaceholder = '999999999999999999';

/// Worst-case handle prefix width used when pre-budgeting before issuing real
/// row-id handles.
const int worstCaseHandleRowId = 999999999;

/// How many rows of each section fit within [toolResultMaxBytes].
class SourceBudgetChoice {
  const SourceBudgetChoice({
    required this.songCount,
    required this.collectionCount,
    required this.genreCount,
    required this.tabCount,
    required this.cut,
  });

  final int songCount;
  final int collectionCount;
  final int genreCount;
  final int tabCount;
  final int cut;
}

/// Formats one song row: `trackId|title|artist|album|durationSec|plays`.
String sourceSongRowText(
  Object trackId, {
  required String title,
  String? artist,
  String? album,
  int? durationSec,
  int? plays,
}) => joinRow([trackId, title, artist, album, durationSec, plays]);

/// Formats one collection row: `ref|kind|title|artist`.
String sourceCollectionRowText(
  String handle, {
  required String kind,
  required String title,
  String? artist,
}) => joinRow([handle, kind, title, artist]);

/// Formats one genre or tab row: `ref|title`.
String sourceNamedRefRowText(String handle, String title) =>
    joinRow([handle, title]);

Map<String, Object?>? _encodeInfo(SourceDetailInfo? info) {
  if (info == null) return null;
  return {
    'title': sanitizeSourceHeadText(info.title),
    if (info.artist != null) 'artist': sanitizeSourceHeadText(info.artist!),
    if (info.year != null) 'year': info.year,
    if (info.trackCount != null) 'trackCount': info.trackCount,
  };
}

/// Builds the JSON payload map for `search_source` and `browse_source`.
Map<String, Object?> buildSourcePayload({
  required String sourceName,
  required SourceDetailInfo? info,
  required List<String> items,
  required List<String> collections,
  required List<String> genres,
  required List<String> tabs,
  required int cut,
  required String? nextHandle,
}) => {
  'source': sanitizeSourceHeadText(sourceName),
  if (info != null) 'info': _encodeInfo(info),
  'items': items,
  if (collections.isNotEmpty) 'collections': collections,
  if (genres.isNotEmpty) 'genres': genres,
  if (tabs.isNotEmpty) 'tabs': tabs,
  'cut': cut,
  'next': ?nextHandle,
};

/// UTF-8 encoded JSON byte length of [payload].
int sourceUtf8JsonBytes(Map<String, Object?> payload) =>
    utf8.encode(jsonEncode(payload)).length;

/// Largest prefix length in `0..total` for which [fits] returns `true`.
int maxFittingSourcePrefix(int total, bool Function(int count) fits) {
  if (total <= 0) return 0;
  if (fits(total)) return total;
  var low = 0;
  var high = total - 1;
  while (low < high) {
    final mid = (low + high + 1) >> 1;
    if (fits(mid)) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return low;
}

/// Picks prefixes of [songRows], [collectionRows], [tabRows], and [genreRows]
/// so the encoded JSON payload stays `<= maxBytes`. Shared between
/// `SourcePortImpl` (pre-insert with worst-case ids/handles) and
/// `SourceTools` (final formatting).
SourceBudgetChoice budgetSourceRows({
  required String sourceName,
  SourceDetailInfo? info,
  required List<String> songRows,
  required List<String> collectionRows,
  List<String> genreRows = const [],
  List<String> tabRows = const [],
  required int initialCut,
  String? nextHandle,
  int maxBytes = toolResultMaxBytes,
}) {
  final totalCards = songRows.length + collectionRows.length;

  int cutFor(int songs, int collections) =>
      initialCut + (totalCards - songs - collections);

  final keptSongs = maxFittingSourcePrefix(
    songRows.length,
    (n) =>
        sourceUtf8JsonBytes(
          buildSourcePayload(
            sourceName: sourceName,
            info: info,
            items: songRows.sublist(0, n),
            collections: const [],
            genres: const [],
            tabs: const [],
            cut: cutFor(n, 0),
            nextHandle: nextHandle,
          ),
        ) <=
        maxBytes,
  );
  final keptSongList = songRows.sublist(0, keptSongs);

  final keptCollections = maxFittingSourcePrefix(
    collectionRows.length,
    (n) =>
        sourceUtf8JsonBytes(
          buildSourcePayload(
            sourceName: sourceName,
            info: info,
            items: keptSongList,
            collections: collectionRows.sublist(0, n),
            genres: const [],
            tabs: const [],
            cut: cutFor(keptSongs, n),
            nextHandle: nextHandle,
          ),
        ) <=
        maxBytes,
  );
  final keptCollectionList = collectionRows.sublist(0, keptCollections);
  final finalCut = cutFor(keptSongs, keptCollections);

  final keptTabs = maxFittingSourcePrefix(
    tabRows.length,
    (n) =>
        sourceUtf8JsonBytes(
          buildSourcePayload(
            sourceName: sourceName,
            info: info,
            items: keptSongList,
            collections: keptCollectionList,
            genres: const [],
            tabs: tabRows.sublist(0, n),
            cut: finalCut,
            nextHandle: nextHandle,
          ),
        ) <=
        maxBytes,
  );
  final keptTabList = tabRows.sublist(0, keptTabs);

  final keptGenres = maxFittingSourcePrefix(
    genreRows.length,
    (n) =>
        sourceUtf8JsonBytes(
          buildSourcePayload(
            sourceName: sourceName,
            info: info,
            items: keptSongList,
            collections: keptCollectionList,
            genres: genreRows.sublist(0, n),
            tabs: keptTabList,
            cut: finalCut,
            nextHandle: nextHandle,
          ),
        ) <=
        maxBytes,
  );

  return SourceBudgetChoice(
    songCount: keptSongs,
    collectionCount: keptCollections,
    genreCount: keptGenres,
    tabCount: keptTabs,
    cut: finalCut,
  );
}

/// The [SourceRowPicker] of the source tools: cuts to [toolResultMaxBytes] with
/// the widest ids and handles a kept row can get.
SourceRowCounts pickSourceRows({
  required String sourceName,
  required SourceDetailInfo? info,
  required List<SourceSongRow> songs,
  required List<SourceCollectionRow> collections,
  required List<SourceTabRow> tabs,
  required int dropped,
  required bool hasNext,
}) {
  final choice = budgetSourceRows(
    sourceName: sourceName,
    info: info,
    songRows: [
      for (final s in songs)
        sourceSongRowText(
          worstCaseTrackIdPlaceholder,
          title: s.title,
          artist: s.artist,
          album: s.album,
          durationSec: s.durationSec,
          plays: s.plays,
        ),
    ],
    collectionRows: [
      for (var i = 0; i < collections.length; i++)
        sourceCollectionRowText(
          'a$worstCaseHandleRowId.$i',
          kind: collections[i].kind,
          title: collections[i].title,
          artist: collections[i].artist,
        ),
    ],
    tabRows: [
      for (var i = 0; i < tabs.length; i++)
        sourceNamedRefRowText('t$worstCaseHandleRowId.$i', tabs[i].title),
    ],
    initialCut: dropped,
    nextHandle: hasNext ? 'n$worstCaseHandleRowId' : null,
  );
  return (
    songs: choice.songCount,
    collections: choice.collectionCount,
    tabs: choice.tabCount,
    cut: choice.cut,
  );
}
