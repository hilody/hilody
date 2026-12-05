import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../library/domain/playlists/playlist_store.dart';
import '../../../library/domain/playlists/playlist_text_rules.dart';
import '../../../library/state/playlists/playlist_providers.dart';
import '../../data/tracks/online_track_writer.dart';
import '../../domain/contract/online_card.dart';
import '../online_data_providers.dart';

final _log = Logger('online.save_playlist');

/// The outcome of [OnlineSavePlaylist.save].
sealed class SavePlaylistResult {
  const SavePlaylistResult();
}

final class PlaylistSaved extends SavePlaylistResult {
  const PlaylistSaved({
    required this.uid,
    required this.name,
    required this.count,
  });

  final String uid;
  final String name;
  final int count;
}

/// Nothing was written: the plugin cannot be written for, or the write
/// failed, or there was no track to save.
final class PlaylistNotSaved extends SavePlaylistResult {
  const PlaylistNotSaved();
}

/// The name a saved playlist gets: [title] cleaned and cut to the playlist
/// limit; [fallback] when nothing is left.
String savedPlaylistName(String title, String fallback) {
  final name = capPlaylistName(cleanPlaylistName(title));
  if (name.isNotEmpty) return name;
  return capPlaylistName(cleanPlaylistName(fallback));
}

/// Saves the tracks of an album or artist page as a new playlist, in one
/// transaction, and takes the playlist back out again on undo.
class OnlineSavePlaylist {
  OnlineSavePlaylist(this._writer, this._playlists);

  final OnlineTrackWriter _writer;
  final PlaylistStore _playlists;

  /// Writes the track cards of [cards] (a repeated id once, the first
  /// [maxPlaylistCards]) and the playlist. Never throws.
  Future<SavePlaylistResult> save(
    String installId, {
    required String title,
    required String fallbackName,
    required List<OnlineCard> cards,
  }) async {
    final seen = <String>{};
    final tracks = [
      for (final c in cards)
        if (c.kind == OnlineCardKind.track && seen.add(c.id)) c,
    ].take(maxPlaylistCards).toList();
    if (tracks.isEmpty) return const PlaylistNotSaved();
    final name = savedPlaylistName(title, fallbackName);
    try {
      final saved = await _writer.saveAsNewPlaylist(
        installId,
        name: name,
        cards: tracks,
      );
      return PlaylistSaved(
        uid: saved.playlistUid,
        name: name,
        count: saved.trackCount,
      );
    } on OnlineWriteRefused {
      _log.warning('save refused, ${tracks.length} cards');
      return const PlaylistNotSaved();
    } on Object catch (e) {
      _log.warning('save failed: ${e.runtimeType}, ${tracks.length} cards');
      return const PlaylistNotSaved();
    }
  }

  /// Deletes the playlist [uid] (its tracks stay in the library). Throws what
  /// the store throws; false when it was already gone.
  Future<bool> undo(String uid) => _playlists.deletePlaylist(uid);
}

final onlineSavePlaylistProvider = Provider<OnlineSavePlaylist>(
  (ref) => OnlineSavePlaylist(
    ref.watch(onlineTrackWriterProvider),
    ref.watch(playlistStoreProvider),
  ),
);
