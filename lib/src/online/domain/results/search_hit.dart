import '../../../library/domain/browse/browse_items.dart';
import '../../../media/domain/track_id.dart';
import '../contract/online_card.dart';
import 'result_kind.dart';
import 'search_place.dart';

/// What makes a result itself across places: two sources may use one id.
typedef HitKey = ({SearchPlace place, ResultKind kind, String id});

/// One result of a search of every place.
sealed class SearchHit {
  const SearchHit();

  HitKey get key;

  SearchPlace get place => key.place;
  ResultKind get kind => key.kind;
}

final class LibrarySongHit extends SearchHit {
  const LibrarySongHit(this.id);

  final TrackId id;

  @override
  HitKey get key =>
      (place: const LibraryPlace(), kind: ResultKind.songs, id: '${id.value}');
}

final class LibraryAlbumHit extends SearchHit {
  const LibraryAlbumHit(this.album);

  final AlbumSummary album;

  @override
  HitKey get key =>
      (place: const LibraryPlace(), kind: ResultKind.albums, id: album.key);
}

final class LibraryArtistHit extends SearchHit {
  const LibraryArtistHit(this.artist);

  final ArtistSummary artist;

  @override
  HitKey get key =>
      (place: const LibraryPlace(), kind: ResultKind.artists, id: artist.key);
}

/// A card of the source [installId].
final class SourceCardHit extends SearchHit {
  const SourceCardHit(this.installId, this.card);

  final String installId;
  final OnlineCard card;

  @override
  HitKey get key => (
    place: PluginPlace(installId),
    kind: resultKindOf(card.kind),
    id: card.id,
  );
}
