import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../media/domain/library_keys.dart';
import '../../../media/domain/remote_covers.dart';
import '../../../media/domain/track_art.dart';
import '../../../platform/state/platform_providers.dart';
import '../../domain/covers/album_cover_candidates.dart';
import '../../domain/covers/cover_file_paths.dart';
import '../../domain/playlists/playlist_models.dart';
import '../browse/detail_providers.dart';
import '../custom_cover_providers.dart';
import '../playlists/playlist_providers.dart';
import '../shown_cover_provider.dart';
import 'cover_dialog_models.dart';
import 'cover_options_waiters.dart';

export 'cover_dialog_models.dart';

final _log = Logger('library.cover_dialog');

/// Options of the cover dialog of one item. A snapshot: later scan or cover
/// changes do not move rows under the user's finger.
final coverDialogOptionsProvider = FutureProvider.autoDispose
    .family<CoverDialogOptions, CustomCoverItem>(_load);

/// The automatic cover of an album or artist: its song cover, else its online
/// one; the preview draws it with the item's own seed.
List<TrackArt> _autoArt(String? coverKey, RemoteCoverRef? remote) => [
  if (coverKey != null)
    TrackArt.local(coverKey: coverKey, seed: '')
  else if (remote != null)
    TrackArt.remote(remote, seed: ''),
];

/// [read], or null when it fails: the dialog works without a name or a photo.
Future<T?> _orNull<T>(Future<T?> read) async {
  try {
    return await read;
  } on Object catch (e, s) {
    _log.warning('reading an album artist failed', e, s);
    return null;
  }
}

/// [coverKey] is the album's own cover (the automatic one under a custom
/// cover); null when it has none.
typedef _Candidate = ({String key, String title, int? year, String? coverKey});

Future<CoverDialogOptions> _load(Ref ref, CustomCoverItem item) async {
  final String name;
  final List<TrackArt> auto;
  final List<_Candidate> candidates;
  switch (item.kind) {
    case CustomCoverKind.album:
      final key = AlbumKey.decode(item.itemKey);
      if (key == null) throw ArgumentError.value(item.itemKey, 'itemKey');
      final album = await firstAsync(ref, albumDetailProvider(key));
      name = album?.title ?? '';
      auto = _autoArt(album?.coverKey, album?.remoteCover);
      candidates = const [];
    case CustomCoverKind.artist:
      final key = ArtistKey.decode(item.itemKey);
      if (key == null) throw ArgumentError.value(item.itemKey, 'itemKey');
      final artist = await firstAsync(ref, artistDetailProvider(key));
      final albums = await firstAsync(ref, artistAlbumsProvider(key));
      // An album artist with no song of its own has no summary: the name and
      // the photo come from where the artist page takes them.
      name =
          artist?.name ??
          await _orNull(firstAsync(ref, artistNameProvider(key))) ??
          '';
      final coverKey =
          artist?.coverKey ??
          albums.allOwn.map((a) => a.coverKey).nonNulls.firstOrNull;
      var remote = artist?.remoteCover;
      if (artist == null &&
          coverKey == null &&
          albums.allOwn.any((a) => a.remoteCover != null)) {
        remote = await _orNull(firstAsync(ref, albumArtistPhotoProvider(key)));
      }
      auto = _autoArt(coverKey, remote);
      final seen = <String>{};
      candidates = [
        for (final a in [...albums.allOwn, ...albums.appears])
          if (a.coverKey != null && seen.add(a.key))
            (key: a.key, title: a.title, year: a.year, coverKey: a.coverKey),
      ].take(artistSuggestionLimit).toList();
    case CustomCoverKind.playlist:
      final detail = await firstAsync(
        ref,
        playlistDetailProvider(item.itemKey),
      );
      name = detail?.summary.name ?? '';
      auto = detail?.summary.autoCovers ?? const [];
      // The track's cover only picks the albums; each suggestion shows the
      // album's own cover, like the album's tile does.
      // Every distinct album of the playlist (no cap: the dialog shows the
      // first rows and builds the rest lazily). The reads run a few at a
      // time ([coverResolveConcurrency]), so a big playlist does not fire
      // hundreds of reads at once.
      final infos = [
        for (final e in detail?.entries ?? const <PlaylistEntryView>[]) e.info,
      ];
      candidates = await _mapBounded(
        albumCoverCandidates(infos, infos.length),
        (c) => _albumCandidate(ref, c),
      );
  }

  final cache = ref.read(appPathsProvider).cacheDir.path;
  final suggestions = await _mapBounded(
    candidates,
    (c) => _suggestion(ref, cache, c),
  );
  final full = await firstAsync(ref, customCoverFileProvider(item));
  final thumb = await firstAsync(ref, customCoverThumbProvider(item));
  return CoverDialogOptions(
    itemName: name,
    automaticCovers: auto,
    current: full == null || thumb == null ? null : (thumb: thumb, full: full),
    suggestions: suggestions.whereType<CoverSuggestion>().toList(),
  );
}

/// Most album reads in flight at once while the dialog options load.
const coverResolveConcurrency = 6;

/// `items.map(f)` awaited with at most [coverResolveConcurrency] calls running
/// at once; the result keeps the order of [items].
Future<List<R>> _mapBounded<T, R>(
  List<T> items,
  Future<R> Function(T) f,
) async {
  final results = List<R?>.filled(items.length, null);
  var next = 0;
  Future<void> worker() async {
    while (next < items.length) {
      final i = next++;
      results[i] = await f(items[i]);
    }
  }

  await Future.wait([
    for (var w = 0; w < coverResolveConcurrency && w < items.length; w++)
      worker(),
  ]);
  return [for (final r in results) r as R];
}

Future<_Candidate> _albumCandidate(Ref ref, AlbumCoverCandidate c) async {
  final album = await firstAsync(ref, albumDetailProvider(c.key));
  return (
    key: c.key.encode(),
    title: c.title,
    year: c.year,
    // An album that cannot be read keeps the track's cover.
    coverKey: album == null ? c.coverKey : album.coverKey,
  );
}

/// The suggestion of [c]: its shown cover (custom first, else the song
/// cover). Null when the album shows none.
Future<CoverSuggestion?> _suggestion(
  Ref ref,
  String cache,
  _Candidate c,
) async {
  final shown = await firstSettled(
    ref,
    shownCoverProvider((
      item: (kind: CustomCoverKind.album, itemKey: c.key),
      automaticCoverKey: c.coverKey,
    )),
  );
  final File? full;
  final File? thumb;
  switch (shown) {
    case ShownCustomCover(:final coverKey, file: final f):
      full = f;
      thumb = thumbBesideFull(coverKey, f) ?? f;
    case ShownAutomaticCover(:final coverKey) when coverKey != null:
      full = songCoverFull(cache, coverKey);
      thumb = songCoverThumb(cache, coverKey);
    default:
      return null;
  }
  return CoverSuggestion(
    albumKey: c.key,
    title: c.title,
    year: c.year,
    thumb: thumb,
    full: full,
  );
}
