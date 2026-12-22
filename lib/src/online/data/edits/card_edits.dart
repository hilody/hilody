import 'package:drift/drift.dart' show Value;

import '../../../database/database.dart' hide TrackEdits;
import '../../../foundation/path/posix_path.dart';
import '../../../library/data/edits/track_edits_store.dart';
import '../../../library/domain/scan/album_grouping.dart';
import '../../../library/domain/scan/artist_split.dart';
import '../../../library/domain/scan/read_rules.dart';
import '../../../library/domain/scan/tag_read.dart';
import '../../../library/domain/tags/extra_tags.dart';
import '../../../library/domain/tags/track_edits.dart';
import '../../../media/domain/library_keys.dart';

/// The original values of a plugin song. [artists] are the separate names of
/// its credit and [artistText] the line it shows; a plugin sends no other
/// tags.
TrackSource pluginTrackSource({
  required String title,
  required List<TrackName> artists,
  required String? artistText,
  required String? album,
  required String? detectedLanguage,
}) => TrackSource(
  title: title,
  artists: [for (final a in artists) a.name],
  artistText: artistText,
  album: album,
  detectedLanguage: detectedLanguage,
);

/// The credit names of a plugin [source], which are never split again.
List<TrackName> pluginSourceNames(TrackSource? source) => [
  for (final name in source?.artists ?? const <String>[])
    if (groupKey(name) case final key when key.isNotEmpty)
      (key: key, name: name),
];

/// A plugin row with the user's edits on top.
typedef EditedCard = ({TracksCompanion row, TrackNames names});

/// Puts [edits] over the original values [base] of a plugin song and sets
/// every tag column of [row], so a cleared field is stored as null. Names
/// typed by the user follow the library's split rules; the plugin's own
/// names are kept as they came. The language of [row] stays unless edited.
EditedCard applyCardEdits(
  TracksCompanion row, {
  required TrackSource base,
  required TrackEdits edits,
  required LibraryReadRules rules,
  required AlbumGrouping grouping,
  required int sourceId,
  required String locator,
}) {
  final f = applyTrackEdits(base.toTagFields(), edits);
  final split = rules.artistSplit;
  final artistEdited = edits.contains(TrackEditField.artist);
  final artists = artistEdited
      ? artistsForRow(f.artists, rules: split)
      : pluginSourceNames(base);
  final artistText = artistEdited ? f.artists.firstOrNull : base.artistText;
  final taggedOwners = artistsForRow(f.albumArtists, rules: split);
  final albumArtist = f.albumArtists.firstOrNull;
  final key = albumKeyFor(
    album: f.album,
    albumArtists: [for (final o in taggedOwners) o.name],
    artists: [for (final a in artists) a.name],
  );
  final album = key == null ? null : f.album;
  final composers = artistsForRow(f.composers, rules: split);
  final composer = f.composers.firstOrNull;
  final genres = artistsForRow(f.genres, rules: rules.genreSplit);
  final genre = genres.isEmpty ? null : genres.map((g) => g.name).join('; ');
  // A plugin song always has a title: clearing it gives the plugin's back.
  final title = f.title ?? base.title;
  final languageEdited = edits.contains(TrackEditField.language);
  return (
    row: row.copyWith(
      title: title == null ? null : Value(title),
      titleSearch: title == null ? null : Value(searchForm(title)),
      titleSort: title == null ? null : Value(sortForm(title)),
      artist: Value(artistText),
      artistSearch: Value(artistText == null ? null : searchForm(artistText)),
      album: Value(album),
      albumSearch: Value(album == null ? null : searchForm(album)),
      albumArtist: Value(albumArtist),
      albumArtistSearch: Value(
        albumArtist == null ? null : searchForm(albumArtist),
      ),
      // Final keys, as the library passes would derive them: a plugin page
      // refreshes albums without running the passes.
      albumTitleKey: Value(
        key == null
            ? null
            : albumTitleKeyWith(
                baseTitleKey: key.titleKey,
                byYear: grouping.byYear,
                year: f.year,
              ),
      ),
      albumArtistKey: Value(
        key == null
            ? null
            : !grouping.byAlbumArtist
            ? ''
            : key.isVa
            ? vaArtistKey(vaAlbumScope(sourceId, folderKeyOf(locator)))
            : key.artistKey,
      ),
      albumBaseTitleKey: Value(key?.titleKey),
      albumBaseArtistKey: Value(key?.artistKey),
      composer: Value(composer),
      composerSearch: Value(
        composers.isEmpty
            ? null
            : searchForm(composers.map((c) => c.name).join(' ')),
      ),
      genre: Value(genre),
      genreSearch: Value(genre == null ? null : searchForm(genre)),
      year: Value(f.year),
      mbAlbumId: Value(f.mbAlbumId),
      trackNo: Value(f.trackNo),
      trackTotal: Value(f.trackTotal),
      discNo: Value(f.discNo),
      discTotal: Value(f.discTotal),
      language: languageEdited ? Value(languageKey(f.languageTag)) : null,
      languageDetected: languageEdited ? const Value(0) : null,
    ),
    names: TrackNames({
      TrackNameTable.artists: artists,
      TrackNameTable.albumArtists: key == null || key.isVa
          ? const []
          : taggedOwners.isNotEmpty
          ? taggedOwners
          : artists.take(1).toList(),
      TrackNameTable.composers: composers,
      TrackNameTable.genres: genres,
    }),
  );
}

/// The `extra_tags` blob [stored] with the release date and description of
/// [edits]; every other key (the plugin's artist and album ids) stays. The
/// same text comes back when nothing changes.
String? editedCardExtraTags(String? stored, TrackEdits edits) {
  final wanted = applyTrackEdits(const TagFields(), edits);
  final now = decodeExtraTags(stored);
  if (now.releaseDate == wanted.releaseDate &&
      now.description == wanted.description) {
    return stored;
  }
  return mergeExtraTags(
    stored,
    releaseDate: wanted.releaseDate,
    description: wanted.description,
  );
}

/// The comment of [edits]; plugin cards have none of their own.
String? editedCardComment(TrackEdits edits) =>
    applyTrackEdits(const TagFields(), edits).comment;

/// The usable edits of [uids], keyed like [uids].
Future<Map<String, UsableTrackEdit>> readCardEdits(
  AppDatabase db,
  Map<String, String> uids,
) async {
  final byUid = await readTrackEditsByUids(db, uids.values);
  return {
    for (final e in uids.entries)
      if (byUid[e.value] case final UsableTrackEdit edit) e.key: edit,
  };
}
