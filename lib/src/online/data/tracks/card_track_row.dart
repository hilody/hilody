import 'package:drift/drift.dart' show Value;

import '../../../database/row_uids.dart';
import '../../../database/tables.dart';
import '../../../foundation/text/unsafe_text.dart' show hasUnpairedSurrogate;
import '../../../library/domain/scan/album_grouping.dart';
import '../../../media/domain/library_keys.dart';
import '../../domain/contract/item_ref.dart';
import '../../domain/contract/online_card.dart';
import 'card_library_names.dart';

/// Throws [ArgumentError] unless [card] is a track with a non-URL, valid UTF-16
/// id.
void validateTrackCard(OnlineCard card) {
  if (card.kind != OnlineCardKind.track) {
    throw ArgumentError.value(card.kind.name, 'card', 'only tracks are saved');
  }
  if (isUrlShapedId(card.id)) {
    throw ArgumentError.value('<id>', 'card.id', 'looks like a URL');
  }
  if (hasUnpairedSurrogate(card.id)) {
    throw ArgumentError.value('<id>', 'card.id', 'is not valid text');
  }
}

/// The snapshot row of a track card. `locator` and `rel_path` are the
/// plugin's id as it came (no format is derived from it). Optional fields
/// are left absent when the card has none, so a later write never erases
/// what an earlier one stored; [webUrl] is decided by the caller (absent,
/// null to clear, or the link). Never sets codec, status or user columns.
///
/// Throws [ArgumentError] for a card that is not a track or whose id looks
/// like a URL or is not valid UTF-16.
TracksCompanion cardTrackRow(
  OnlineCard card, {
  required int sourceId,
  required String sourceUid,
  required String? coverUrl,
  required Value<String?> webUrl,
  required int now,
  CardLibraryNames? libraryNames,
  String? storedAlbum,
  AlbumGrouping grouping = AlbumGrouping.defaults,
  Value<String?> detectedLanguage = const Value(null),
}) {
  validateTrackCard(card);
  final artist = card.artist;
  final album = card.album?.name ?? storedAlbum;
  final key = (libraryNames ?? cardLibraryNames(card, storedAlbum: storedAlbum))
      .albumKey;
  final columns = cardAlbumColumns(album, key, grouping: grouping);
  final language = detectedLanguage.present
      ? languageKey(detectedLanguage.value)
      : null;
  return TracksCompanion.insert(
    uid: trackUid(sourceUid, card.id),
    sourceId: sourceId,
    locator: card.id,
    relPath: card.id,
    title: card.title,
    titleSearch: Value(searchForm(card.title)),
    titleSort: Value(sortForm(card.title)),
    artist: Value.absentIfNull(artist),
    artistSearch: Value.absentIfNull(
      artist == null ? null : searchForm(artist),
    ),
    album: columns.album,
    albumSearch: columns.albumSearch,
    albumTitleKey: columns.albumTitleKey,
    albumArtistKey: columns.albumArtistKey,
    albumBaseTitleKey: columns.albumBaseTitleKey,
    albumBaseArtistKey: columns.albumBaseArtistKey,
    language: detectedLanguage.present ? Value(language) : const Value.absent(),
    languageDetected: detectedLanguage.present
        ? Value(language == null ? 0 : 1)
        : const Value.absent(),
    durationMs: Value.absentIfNull(card.duration?.inMilliseconds),
    coverUrl: Value.absentIfNull(coverUrl),
    webUrl: webUrl,
    addedAt: now,
    updatedAt: now,
  );
}

/// Album text, search and grouping always move together.
TracksCompanion cardAlbumColumns(
  String? album,
  AlbumKey? key, {
  AlbumGrouping grouping = AlbumGrouping.defaults,
}) => album == null
    ? const TracksCompanion()
    : TracksCompanion(
        album: Value(album),
        albumSearch: Value(searchForm(album)),
        albumTitleKey: Value(
          key == null
              ? null
              : albumTitleKeyWith(
                  baseTitleKey: key.titleKey,
                  byYear: grouping.byYear,
                ),
        ),
        albumArtistKey: Value(
          key == null
              ? null
              : grouping.byAlbumArtist
              ? key.artistKey
              : '',
        ),
        albumBaseTitleKey: Value(key?.titleKey),
        albumBaseArtistKey: Value(key?.artistKey),
      );
