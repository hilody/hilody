import 'dart:convert';

import '../domain/conversation/track_ref_snapshot.dart';

/// What the open tool card shows as the result.
sealed class ToolResultView {
  const ToolResultView();
}

/// A list of songs (search, queue, playlist, most played): one compact song
/// row each, every row the call returned.
final class ToolSongs extends ToolResultView {
  const ToolSongs(this.tracks);

  final List<TrackRefSnapshot> tracks;
}

/// A list of anything else (playlists, track info details): one short text
/// line per row.
final class ToolLines extends ToolResultView {
  const ToolLines(this.lines);

  final List<String> lines;
}

/// Not a list: the text, cut to a size a card can hold.
final class ToolText extends ToolResultView {
  const ToolText(this.text);

  final String text;
}

/// One row from `list_sources`.
class SourceListEntry {
  const SourceListEntry({
    required this.id,
    required this.name,
    required this.state,
    this.isCurrent = false,
  });

  final String id;
  final String name;
  final String state;
  final bool isCurrent;
}

/// Result of `list_sources`: installed sources and which one is current.
final class ToolSourcesList extends ToolResultView {
  const ToolSourcesList(this.entries, {this.currentId});

  final List<SourceListEntry> entries;
  final String? currentId;
}

/// Metadata header of a source album, artist, or playlist page (no
/// description).
class SourceInfoView {
  const SourceInfoView({
    required this.title,
    this.artist,
    this.year,
    this.trackCount,
  });

  final String title;
  final String? artist;
  final int? year;
  final int? trackCount;
}

/// One collection (`album`, `artist`, `playlist`) returned by a source call.
class SourceCollectionItem {
  const SourceCollectionItem({
    required this.kind,
    required this.title,
    this.artist = '',
  });

  final String kind;
  final String title;
  final String artist;
}

/// Structured result of `search_source` or `browse_source`: optional info
/// header, songs, collections, genres, and tabs kept strictly separate.
final class ToolSourceResult extends ToolResultView {
  const ToolSourceResult({
    this.info,
    this.songs = const [],
    this.collections = const [],
    this.genres = const [],
    this.tabs = const [],
  });

  final SourceInfoView? info;
  final List<TrackRefSnapshot> songs;
  final List<SourceCollectionItem> collections;
  final List<String> genres;
  final List<String> tabs;

  bool get isEmpty =>
      info == null &&
      songs.isEmpty &&
      collections.isEmpty &&
      genres.isEmpty &&
      tabs.isEmpty;
}

const _maxPlainChars = 1500;

/// Where a tool puts the song in its `|` rows: (track id, title, artist)
/// cell indexes. Only tools rendered as compact song rows are here;
/// `get_track_info` stays raw lines so genre, language, and duration remain
/// visible when the card is opened (audit 09-15).
const _songCells = <String, (int, int, int)>{
  'search_library': (0, 1, 2),
  'get_queue': (1, 2, 3),
  'get_playlist_tracks': (1, 2, 3),
  'get_listening_stats': (1, 2, 3),
};

/// Whether [tool] counts its `items` as songs in headers and summaries.
bool isSongListTool(String tool) =>
    _songCells.containsKey(tool) ||
    tool == 'get_track_info' ||
    tool == 'search_source' ||
    tool == 'browse_source';

/// Decodes [text] as a JSON object once, or returns null when it is not a JSON
/// object.
Map<String, Object?>? decodeToolResult(String text) {
  final trimmed = text.trim();
  if (!trimmed.startsWith('{')) return null;
  try {
    final decoded = jsonDecode(trimmed);
    return decoded is Map ? decoded.cast<String, Object?>() : null;
  } on FormatException {
    return null;
  }
}

/// Rows of a list result from an already-decoded JSON object, or null.
List<String>? itemsOfDecodedResult(Map<String, Object?>? decoded) {
  final raw = decoded?['items'];
  if (raw is! List) return null;
  return [for (final r in raw) '$r'];
}

/// Rows of a list result, or null when [text] is not one.
List<String>? itemsOfToolResult(String text) =>
    itemsOfDecodedResult(decodeToolResult(text));

/// The result of tool [tool] as the open card shows it.
ToolResultView toolResultView(String tool, String resultText) =>
    toolResultViewFromDecoded(tool, resultText, decodeToolResult(resultText));

/// Builds a [ToolResultView] from an already-decoded JSON object [decoded]
/// without decoding [resultText] a second time (audit 09-18).
ToolResultView toolResultViewFromDecoded(
  String tool,
  String resultText,
  Map<String, Object?>? decoded,
) {
  final text = resultText.trim();
  if (tool == 'list_sources' && decoded != null && decoded['items'] is List) {
    return _parseSourcesList(decoded);
  }
  if ((tool == 'search_source' || tool == 'browse_source') && decoded != null) {
    return _parseSourceResult(decoded);
  }
  final items = itemsOfDecodedResult(decoded);
  if (items == null) {
    return ToolText(
      text.length > _maxPlainChars
          ? '${text.substring(0, _maxPlainChars)}…'
          : text,
    );
  }
  final cells = _songCells[tool];
  if (cells != null) {
    final songs = <TrackRefSnapshot>[];
    for (final row in items) {
      final c = splitToolRow(row);
      if (c.length <= cells.$2) break;
      songs.add(
        TrackRefSnapshot(
          trackId: int.tryParse(c[cells.$1]) ?? 0,
          title: c[cells.$2],
          artist: c.length > cells.$3 ? c[cells.$3] : '',
        ),
      );
    }
    if (songs.length == items.length) return ToolSongs(songs);
  }
  return ToolLines([for (final r in items) r.replaceAll('|', ' | ')]);
}

ToolSourcesList _parseSourcesList(Map<String, Object?> decoded) {
  final current = decoded['current'] is String
      ? decoded['current'] as String
      : null;
  final rawItems = decoded['items'] as List;
  final entries = <SourceListEntry>[];
  for (final r in rawItems) {
    final c = splitToolRow('$r');
    if (c.length < 3) continue;
    entries.add(
      SourceListEntry(
        id: c[0],
        name: c[1].isNotEmpty ? c[1] : c[0],
        state: c[2],
        isCurrent: current != null && c[0] == current,
      ),
    );
  }
  return ToolSourcesList(entries, currentId: current);
}

ToolSourceResult _parseSourceResult(Map<String, Object?> decoded) {
  SourceInfoView? info;
  final rawInfo = decoded['info'];
  if (rawInfo is Map) {
    final title = rawInfo['title'];
    if (title is String && title.trim().isNotEmpty) {
      final artist = rawInfo['artist'];
      final year = rawInfo['year'];
      final trackCount = rawInfo['trackCount'];
      info = SourceInfoView(
        title: title.trim(),
        artist: artist is String && artist.trim().isNotEmpty
            ? artist.trim()
            : null,
        year: year is int ? year : null,
        trackCount: trackCount is int ? trackCount : null,
      );
    }
  }

  final songs = <TrackRefSnapshot>[];
  final rawItems = decoded['items'];
  if (rawItems is List) {
    for (final r in rawItems) {
      final c = splitToolRow('$r');
      if (c.length < 2) continue;
      songs.add(
        TrackRefSnapshot(
          trackId: int.tryParse(c[0]) ?? 0,
          title: c[1],
          artist: c.length > 2 ? c[2] : '',
        ),
      );
    }
  }

  final collections = <SourceCollectionItem>[];
  final rawCollections = decoded['collections'];
  if (rawCollections is List) {
    for (final r in rawCollections) {
      final c = splitToolRow('$r');
      if (c.length < 3) continue;
      collections.add(
        SourceCollectionItem(
          kind: c[1],
          title: c[2],
          artist: c.length > 3 ? c[3] : '',
        ),
      );
    }
  }

  final genres = _namedRefTitles(decoded['genres']);
  final tabs = _namedRefTitles(decoded['tabs']);

  return ToolSourceResult(
    info: info,
    songs: songs,
    collections: collections,
    genres: genres,
    tabs: tabs,
  );
}

List<String> _namedRefTitles(Object? raw) {
  if (raw is! List) return const [];
  final out = <String>[];
  for (final r in raw) {
    final c = splitToolRow('$r');
    final title = c.length > 1 ? c[1].trim() : c.first.trim();
    if (title.isNotEmpty) out.add(title);
  }
  return out;
}

/// Cells of a tool row: split at `|`, with the escapes of a cell (`\|`, `\\`,
/// `\n`, `\r`) undone.
List<String> splitToolRow(String row) {
  final cells = <String>[];
  final cell = StringBuffer();
  for (var i = 0; i < row.length; i++) {
    final c = row[i];
    if (c == r'\' && i + 1 < row.length) {
      final n = row[++i];
      cell.write(switch (n) {
        'n' => '\n',
        'r' => '\r',
        '|' || r'\' => n,
        _ => '\\$n',
      });
    } else if (c == '|') {
      cells.add(cell.toString());
      cell.clear();
    } else {
      cell.write(c);
    }
  }
  cells.add(cell.toString());
  return cells;
}
