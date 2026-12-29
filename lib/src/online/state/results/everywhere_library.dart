import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/domain/browse/browse_items.dart';
import '../../../library/domain/search/library_search.dart';
import '../../../library/state/library_search_provider.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/results/result_kind.dart';
import '../../domain/results/result_order.dart';
import '../../domain/results/search_hit.dart';

/// The library as one place of the search of every place: it listens to the
/// Search screen's own reads and hands them out as results. "Tất cả" reads one
/// shelf of albums and artists, a chip all of them.
class EverywhereLibrary {
  EverywhereLibrary(this._ref, this._query, this._changed);

  final Ref _ref;
  final String _query;
  final void Function() _changed;

  late final _songs = _listen(librarySearchSongsProvider(_query));
  final _albums = <int, ProviderSubscription<AsyncValue<List<AlbumSummary>>>>{};
  final _artists =
      <int, ProviderSubscription<AsyncValue<List<ArtistSummary>>>>{};

  ProviderSubscription<AsyncValue<T>> _listen<T>(StreamProvider<T> provider) =>
      _ref.listen(provider, (_, _) => _changed(), onError: (_, _) {});

  ProviderSubscription<AsyncValue<List<AlbumSummary>>> _albumCards(int limit) =>
      _albums[limit] ??= _listen(
        librarySearchAlbumCardsProvider((query: _query, limit: limit)),
      );

  ProviderSubscription<AsyncValue<List<ArtistSummary>>> _artistCards(
    int limit,
  ) => _artists[limit] ??= _listen(
    librarySearchArtistCardsProvider((query: _query, limit: limit)),
  );

  /// Starts the reads "Tất cả" needs.
  void open() {
    _songs;
    _albumCards(librarySearchShelfLimit);
    _artistCards(librarySearchShelfLimit);
  }

  static bool _pending(AsyncValue<Object?> v) =>
      !v.hasValue && !v.hasError || v.hasError && v.isLoading;

  /// An error over rows already read keeps them.
  static bool _failed(AsyncValue<Object?> v) =>
      !v.hasValue && v.hasError && !v.isLoading;

  /// Whether a read the chip [chip] shows has failed; null = "Tất cả".
  bool failed(ResultKind? chip) => chip == null
      ? ResultKind.values.any((kind) => _failedOf(kind, chip: false))
      : _failedOf(chip, chip: true);

  bool _failedOf(ResultKind kind, {required bool chip}) => switch (kind) {
    ResultKind.songs => _failed(_songs.read()),
    ResultKind.albums => _cardsFailed(_albumCards, chip: chip),
    ResultKind.artists => _cardsFailed(_artistCards, chip: chip),
    ResultKind.playlists => false,
  };

  /// A chip needs all cards: the shelf is not passed off as the whole list.
  bool _cardsFailed<T>(
    ProviderSubscription<AsyncValue<List<T>>> Function(int limit) read, {
    required bool chip,
  }) =>
      _failed(read(librarySearchShelfLimit).read()) ||
      chip && _failed(read(librarySearchCardLimit).read());

  int get songCount => _songs.read().value?.length ?? 0;

  PlaceHits hits(ResultKind kind, {required bool chip}) {
    switch (kind) {
      case ResultKind.songs:
        final v = _songs.read();
        final ids = v.value ?? const <TrackId>[];
        return (
          hits: [
            for (final id in ids.take(librarySearchCardLimit))
              LibrarySongHit(id),
          ],
          pending: _pending(v),
        );
      case ResultKind.albums:
        return _cards(_albumCards, LibraryAlbumHit.new, chip: chip);
      case ResultKind.artists:
        return _cards(_artistCards, LibraryArtistHit.new, chip: chip);
      case ResultKind.playlists:
        return (hits: const [], pending: false);
    }
  }

  PlaceHits _cards<T>(
    ProviderSubscription<AsyncValue<List<T>>> Function(int limit) read,
    SearchHit Function(T) hit, {
    required bool chip,
  }) {
    var v = read(librarySearchShelfLimit).read();
    var pending = _pending(v);
    if (chip) {
      final all = read(librarySearchCardLimit).read();
      pending = _pending(all);
      // The shelf already on screen stays while the rest is read.
      if (all.hasValue) v = all;
    }
    return (
      hits: [for (final card in v.value ?? <T>[]) hit(card)],
      pending: pending,
    );
  }

  void retry() {
    _ref
      ..invalidate(librarySearchSongsProvider(_query))
      ..invalidate(librarySearchAlbumsProvider(_query))
      ..invalidate(librarySearchArtistsProvider(_query));
    for (final limit in _albums.keys) {
      _ref.invalidate(
        librarySearchAlbumCardsProvider((query: _query, limit: limit)),
      );
    }
    for (final limit in _artists.keys) {
      _ref.invalidate(
        librarySearchArtistCardsProvider((query: _query, limit: limit)),
      );
    }
  }
}
