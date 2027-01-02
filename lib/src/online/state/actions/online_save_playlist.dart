import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../library/domain/playlists/playlist_text_rules.dart';
import '../../../media/domain/track_id.dart';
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
    this.addedToLibrary = const [],
  });

  final String uid;
  final String name;
  final int count;
  final List<TrackId> addedToLibrary;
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
/// transaction, and takes the playlist (and newly added songs) back out on
/// undo.
class OnlineSavePlaylist {
  OnlineSavePlaylist(this._writer);

  final OnlineTrackWriter _writer;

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
        addedToLibrary: saved.addedToLibrary,
      );
    } on OnlineWriteRefused {
      _log.warning('save refused, ${tracks.length} cards');
      return const PlaylistNotSaved();
    } on Object catch (e) {
      _log.warning('save failed: ${e.runtimeType}, ${tracks.length} cards');
      return const PlaylistNotSaved();
    }
  }

  /// [save] for rows that exist already, repeats kept. Never throws.
  Future<SavePlaylistResult> saveTracks({
    required String title,
    required String fallbackName,
    required List<TrackId> ids,
  }) async {
    final name = savedPlaylistName(title, fallbackName);
    try {
      final saved = await _writer.saveTracksAsNewPlaylist(name, ids);
      return PlaylistSaved(
        uid: saved.playlistUid,
        name: name,
        count: saved.trackCount,
        addedToLibrary: saved.addedToLibrary,
      );
    } on Object catch (e) {
      _log.warning('save failed: ${e.runtimeType}, ${ids.length} tracks');
      return const PlaylistNotSaved();
    }
  }

  /// Deletes the saved playlist and releases the tracks it newly put in the
  /// library when nothing else holds them. Throws what the writer throws;
  /// false when the playlist was already gone.
  Future<bool> undo(PlaylistSaved saved) =>
      _writer.undoSaveAsNewPlaylist(saved.uid, saved.addedToLibrary);
}

final onlineSavePlaylistProvider = Provider<OnlineSavePlaylist>(
  (ref) => OnlineSavePlaylist(ref.watch(onlineTrackWriterProvider)),
);
