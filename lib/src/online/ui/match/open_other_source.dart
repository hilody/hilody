import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/state/browse/song_list_providers.dart'
    show trackRowLoaderProvider;
import '../../../library/state/menus/other_source_entry.dart';
import '../../../library/state/play/play_requests.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/state/play_failure_providers.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/match/play_result.dart';
import '../../state/match/match_states.dart';
import '../../state/match/other_places.dart';
import '../../state/online_data_providers.dart';
import 'choose_version_sheet.dart';
import 'playable_ids.dart';

final _log = Logger('online.match');

/// A song of a source that plays, to be heard somewhere else.
typedef OtherSong = ({
  String installId,
  OnlineCard card,

  /// Its row, when it has one.
  TrackId? track,

  /// The queue entry the sheet was opened on.
  int? entryId,
});

/// Null for a song that is not a plugin's.
OtherSong? otherSongOf(TrackInfo info, {int? entryId}) {
  final remote = info.remote;
  if (remote == null) return null;
  final ms = info.durationMs;
  return (
    installId: remote.installId,
    card: OnlineCard(
      kind: OnlineCardKind.track,
      id: remote.locator,
      title: info.title,
      artist: info.artist,
      album: info.album == null ? null : CardRef(name: info.album!),
      duration: ms == null ? null : Duration(milliseconds: ms),
      artworkUrl: remote.coverUrl,
      webUrl: remote.webUrl,
    ),
    track: info.id,
    entryId: entryId,
  );
}

/// What the menu of [song] shows; null for no row. [remote] is set for a song
/// with a row: its source is then judged by the account that wrote it. Never
/// throws, and gives up after [limit].
Future<OtherSourceOffer?> otherSourceOffer(
  ProviderContainer container,
  AppLocalizations l10n,
  OtherSong song, {
  TrackInfo? info,
  Duration limit = otherPlaceWait,
}) async {
  Future<OtherSourceOffer?> read() async {
    if (isViewOnlySource(container, song.installId)) return null;
    final match = await container.read(playMatchStoreProvider).chosenOf((
      installId: song.installId,
      itemId: song.card.id,
    ));
    // A remembered version keeps the row: it is the way back.
    if (match == null) {
      // No length is a live station; a blocked song may never have had one.
      if (song.card.duration == null && !isBlockedSong(container, song.track)) {
        return null;
      }
      if (!await hasOtherPlace(
        container,
        song.installId,
        wanted: wantedSongOf(song.card),
        track: song.track,
      )) {
        return null;
      }
    }
    final target = match?.targetInstall;
    final usable =
        match != null &&
        _canPlay(container, song.installId, info) &&
        (target == null ||
            container.read(remoteSourcesProvider).stateOfInstall(target) ==
                TrackSourceState.available);
    return OtherSourceOffer(
      playingFrom: usable ? versionPlaceName(container, l10n, target) : null,
      open: (context) => openOtherSource(container, context, song),
    );
  }

  try {
    return await read().timeout(limit);
  } on Object catch (e) {
    // The menu opens without the row.
    _log.warning('reading the other places failed: ${e.runtimeType}');
    return null;
  }
}

bool _canPlay(ProviderContainer container, String installId, TrackInfo? info) {
  final sources = container.read(remoteSourcesProvider);
  final state = info?.remote == null
      ? sources.stateOfInstall(installId)
      : sources.stateOf(info!.remote);
  return state == TrackSourceState.available;
}

/// The [OtherSourceEntry] of the app.
class OtherSourceEntryImpl implements OtherSourceEntry {
  const OtherSourceEntryImpl();

  @override
  Future<OtherSourceOffer?> offer(
    ProviderContainer container,
    AppLocalizations l10n,
    TrackInfo info, {
    int? queueEntryId,
    Duration? limit,
  }) async {
    final song = otherSongOf(info, entryId: queueEntryId);
    return song == null
        ? null
        : otherSourceOffer(
            container,
            l10n,
            song,
            info: info,
            limit: limit ?? otherPlaceWait,
          );
  }
}

/// Plays [track] from its own row: [entryId] when it still holds it, else
/// right after the current song.
final playOriginalProvider =
    Provider<Future<void> Function(TrackId track, {int? entryId})>((ref) {
      final player = ref.watch(playerControllerProvider);
      return (track, {entryId}) {
        final queue = player.queueState;
        final at = entryId == null ? -1 : queue.indexOfEntry(entryId);
        return at >= 0 && queue.items[at].trackId == track
            ? player.playEntry(entryId!)
            : player.playNow(track);
      };
    });

/// "Chọn bản" for [song], always asking: nothing plays or changes until the
/// user taps. A blocked song remembers the pick and keeps its place in the
/// queue; any other song is swapped for this play only.
Future<void> openOtherSource(
  ProviderContainer container,
  BuildContext context,
  OtherSong song,
) async {
  final l10n = AppLocalizations.of(context);
  // The menu or notice that asked is closing: the sheet opens on the root.
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.maybeOf(navigator.context);
  try {
    final PlayKey key = (installId: song.installId, itemId: song.card.id);
    final store = container.read(playMatchStoreProvider);
    final track = song.track;
    final info = track == null
        ? null
        : (await container.read(trackRowLoaderProvider)([track])).firstOrNull;
    final chosen = await store.chosenOf(key);
    if (!navigator.mounted) return;
    final available = _canPlay(container, song.installId, info);
    final blocked = isBlockedSong(container, track);
    // What the sheet says and does is fixed when it opens.
    final remember = available && (blocked || chosen != null);
    final original = !available || blocked && chosen == null
        ? null
        : SourceVersion(song.installId, song.card);
    final remembered = !available || blocked || chosen == null
        ? null
        : await _versionOf(container, chosen);
    if (!navigator.mounted) return;
    final inUse = remembered ?? (blocked ? null : original);
    final picked = await showChooseVersionSheet(
      navigator.context,
      wanted: wantedSongOf(song.card),
      search: true,
      caption: remember
          ? l10n.onlineMatchCaptionChange
          : l10n.onlineOtherSourceOnce,
      pinned: [?original, ?remembered],
      exclude: {song.installId},
      isCurrent: (v) => identical(v, inUse),
      noneText: l10n.onlineOtherSourceNone,
    );
    if (picked == null) return;

    final playing = container.read(nowPlayingProvider).value;
    final here = track != null && playing?.trackId == track;
    final toOriginal = identical(picked, original);
    // Already what plays; a stopped song with a failure is tried again.
    if (here &&
        !container.read(playFailuresProvider).containsKey(track) &&
        (toOriginal && chosen == null || identical(picked, remembered))) {
      return;
    }
    final requests = container.read(playRequestsProvider.notifier);
    final overrules = container.read(playOverrulesProvider);
    // reuse-ok: play-request: contract site: number at the pick, isNewest right before the play
    final request = requests.begin();
    final overruled = overrules.value;
    bool newest() => requests.isNewest(request) && overrules.value == overruled;
    final writer = container.read(onlineTrackWriterProvider);
    Future<TrackId> own() async =>
        track ?? (await writer.upsertCards(song.installId, [song.card])).single;
    Future<void> playOwn() async {
      final id = await own();
      if (!newest()) return;
      container.read(startedSongsProvider).remove(id);
      await container.read(playOriginalProvider)(
        id,
        entryId: song.entryId ?? (here ? playing?.entryId : null),
      );
    }

    if (toOriginal) {
      if (chosen != null) await store.forget(key);
      await playOwn();
    } else if (identical(picked, remembered)) {
      await playOwn();
    } else if (remember) {
      // The row the pick is remembered for has to be there to play it.
      await own();
      final saved = await container
          .read(matchControllerProvider.notifier)
          .remember(key, picked);
      if (saved != null) await playOwn();
    } else {
      final id = switch (picked) {
        LibraryVersion(:final info) => info.id,
        SourceVersion(:final installId, :final card) =>
          (await writer.upsertCards(installId, [card])).single,
      };
      if (!newest()) return;
      container.read(startedSongsProvider).remove(id);
      await container.read(playNowProvider)(id, replacing: song.entryId);
    }
  } on Object catch (e) {
    _log.warning('listening on another source failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryPlayFailed);
    }
  }
}

/// The remembered version as a row of the sheet; null when it cannot play now.
Future<PlayVersion?> _versionOf(
  ProviderContainer container,
  StoredMatch match,
) async {
  final info = (await container.read(trackRowLoaderProvider)([match.track]))
      .firstOrNull;
  if (info == null) return null;
  final target = match.targetInstall;
  if (target == null) return LibraryVersion(info);
  final card = otherSongOf(info)?.card;
  return card == null ||
          container.read(remoteSourcesProvider).stateOfInstall(target) !=
              TrackSourceState.available
      ? null
      : SourceVersion(target, card);
}
