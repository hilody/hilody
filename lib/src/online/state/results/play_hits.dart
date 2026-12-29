import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../library/state/cloud/browse/browse_track_writer_provider.dart';
import '../../../library/state/cloud/browse/viewed_cloud_account.dart';
import '../../../library/state/play/play_requests.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/domain/playback_commands.dart';
import '../../../playback/state/playback_providers.dart';
import '../../data/tracks/online_track_writer.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/results/search_hit.dart';
import '../../domain/results/search_place.dart';
import '../../domain/tracks/play_window.dart';
import '../online_data_providers.dart';
import '../search/online_play.dart' show OnlinePlayResult;

export '../search/online_play.dart' show OnlinePlayResult;

final _log = Logger('online.play');

bool _isSong(SearchHit hit) => switch (hit) {
  LibrarySongHit() || CloudSongHit() => true,
  SourceCardHit(:final card) => card.kind == OnlineCardKind.track,
  LibraryAlbumHit() ||
  LibraryArtistHit() ||
  CloudAlbumHit() ||
  CloudArtistHit() => false,
};

/// `BrowseTrackWriter.ensureTrack`: the track rows of songs of one account.
typedef EnsureCloudTracks = Future<List<TrackId>> Function(
  String accountUid,
  List<CloudSongItem> items, {
  int? priorityIndex,
});

/// Plays a list that mixes the library, several sources and cloud accounts.
/// Logs kinds and counts only, never titles or links.
class PlayHitsAction {
  PlayHitsAction({
    required this.writer,
    required this.requests,
    required this.commands,
    required this.ensureCloud,
  });

  final OnlineTrackWriter writer;
  final EnsureCloudTracks ensureCloud;
  final PlayRequests requests;
  final PlaybackCommands commands;

  /// [rows] are the rows on screen (grey ones and other kinds are skipped),
  /// [tapped] the row the queue starts at; null = the first. The queue is at
  /// most 200 songs around it, written place by place; a source or account that
  /// cannot be written is left out, unless it holds [tapped]; with no song left
  /// the result says why. [onPlayed] gets the track ids of the rows that are
  /// not the library's once the player has taken them.
  Future<OnlinePlayResult> play(
    List<SearchHit?> rows, {
    SearchHit? tapped,
    bool shuffle = false,
    required PlayContext context,
    void Function(Map<HitKey, TrackId> ids)? onPlayed,
  }) async {
    final songs = [
      for (final hit in rows.nonNulls)
        if (_isSong(hit)) hit,
    ];
    final at = tapped == null
        ? 0
        : songs.indexWhere((h) => h.key == tapped.key);
    if (at < 0 || songs.isEmpty) return OnlinePlayResult.failed;
    // reuse-ok: play-request: contract site: number in the synchronous part, isNewest right before playIds
    final request = requests.begin();
    final window = playWindow(songs, at);
    final first = window.items[window.index];
    // The tapped song's place is written first: when it refuses, no other one
    // is written for nothing.
    final groups = <SearchPlace, List<SearchHit>>{
      if (first is! LibrarySongHit) first.place: [],
    };
    for (final hit in window.items) {
      if (hit is! LibrarySongHit) (groups[hit.place] ??= []).add(hit);
    }
    final written = <HitKey, TrackId>{};
    OnlinePlayResult? failure;
    for (final MapEntry(key: place, value: group) in groups.entries) {
      final holdsTapped = tapped != null && first.place == place;
      try {
        final ids = switch (place) {
          PluginPlace(:final installId) => await writer.upsertCards(installId, [
            for (final hit in group.whereType<SourceCardHit>()) hit.card,
          ]),
          CloudPlace(:final accountUid) => await ensureCloud(
            accountUid,
            [for (final hit in group.whereType<CloudSongHit>()) hit.song],
            priorityIndex: holdsTapped
                ? group.indexWhere((h) => h.key == first.key)
                : null,
          ),
          AllPlaces() || LibraryPlace() => const <TrackId>[],
        };
        for (var i = 0; i < ids.length; i++) {
          written[group[i].key] = ids[i];
        }
      } on OnlineWriteRefused {
        _log.warning('play refused, ${group.length} cards');
        failure ??= OnlinePlayResult.refused;
        if (holdsTapped) return OnlinePlayResult.refused;
      } on Object catch (e) {
        _log.warning('play failed: ${e.runtimeType}, ${group.length} songs');
        failure ??= OnlinePlayResult.failed;
        if (holdsTapped) return OnlinePlayResult.failed;
      }
    }
    // A newer tap (here or in the library) owns the player now.
    if (!requests.isNewest(request)) return OnlinePlayResult.superseded;
    final ids = <TrackId>[];
    var start = 0;
    for (final hit in window.items) {
      final id = hit is LibrarySongHit ? hit.id : written[hit.key];
      if (id == null) continue;
      if (hit.key == first.key) start = ids.length;
      ids.add(id);
    }
    // Not `declined`: the player was not asked, so it has said nothing.
    if (ids.isEmpty) return failure ?? OnlinePlayResult.failed;
    try {
      final started = await playIds(
        commands,
        ids,
        context,
        shuffle: shuffle,
        startIndex: tapped == null ? null : start,
      );
      // A refused play keeps the old queue, so its mark stays too.
      if (!started) return OnlinePlayResult.declined;
    } on Object catch (e) {
      _log.warning('play failed: ${e.runtimeType}, ${ids.length} songs');
      return OnlinePlayResult.failed;
    }
    try {
      if (requests.isNewest(request)) onPlayed?.call(written);
    } on Object catch (e) {
      // The mark is a nicety: it never fails the play.
      _log.warning('play mark failed: ${e.runtimeType}');
    }
    return OnlinePlayResult.played;
  }
}

final playHitsActionProvider = Provider<PlayHitsAction>(
  (ref) => PlayHitsAction(
    writer: ref.watch(onlineTrackWriterProvider),
    requests: ref.read(playRequestsProvider.notifier),
    commands: ref.watch(playbackCommandsProvider),
    // Read at the first cloud song: a list without one needs no writer.
    ensureCloud: (uid, items, {priorityIndex}) async {
      await keepViewedCloudAccount(ref.read, uid);
      return ref
          .read(browseTrackWriterProvider)
          .ensureTrack(uid, items, priorityIndex: priorityIndex);
    },
  ),
);
