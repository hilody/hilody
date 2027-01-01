import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/remote_track_info.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/domain/play_failure.dart';
import '../../../playback/state/play_failure_providers.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../domain/match/play_candidate.dart';
import '../../domain/match/play_result.dart';
import '../source/playing_sources_provider.dart';
import 'match_states.dart';

final _log = Logger('online.match');

/// How long a menu or a notice waits to learn whether there is another place.
const otherPlaceWait = Duration(milliseconds: 500);

/// Whether [track] was refused or dropped by its source in this session.
bool isBlockedSong(ProviderContainer container, TrackId? track) =>
    track != null &&
    switch (container.read(playFailuresProvider)[track]?.kind) {
      PlayFailureKind.restricted || PlayFailureKind.gone => true,
      _ => false,
    };

/// Whether [wanted], a song of [installId] (its row [track], when it has one),
/// can be looked for anywhere else. Asks no source; too slow or failing is no.
Future<bool> hasOtherPlace(
  ProviderContainer container,
  String installId, {
  required WantedSong wanted,
  TrackId? track,
}) async {
  Future<bool> check() async {
    final sources = [
      for (final row in container.read(playingSourcesProvider).value ?? const [])
        row.installId,
    ];
    if (sources.any((id) => id != installId)) return true;
    // With this source alone, the Library may still hold another copy. Drop
    // this step to offer other sources only; the sheet searches it anyway.
    final library = await container
        .read(playMatcherProvider)
        .libraryVersions(wanted);
    return library.any((m) {
      if (m.item case LibraryVersion(:final info)) {
        return m.sameSong &&
            info.id != track &&
            info.remote?.installId != installId;
      }
      return false;
    });
  }

  try {
    return await check().timeout(otherPlaceWait);
  } on Object catch (e) {
    _log.fine('other places unknown: ${e.runtimeType}');
    return false;
  }
}

/// Where the song of [remote] plays from instead of its own source: the
/// [name] of a source, or no name for the Library copy. Null while it plays
/// from its own, also when either source may not play now.
final playingFromProvider = Provider.autoDispose
    .family<({String? name})?, RemoteTrackInfo>((ref, remote) {
      final matched = ref.watch(
        matchedTracksProvider(remote.installId)
            .select((m) => m.value?[remote.locator]),
      );
      if (matched == null) return null;
      final target = matched.targetInstall;
      return ref.watch(
        remoteSourcesProvider.select((s) {
          if (s.stateOf(remote) != TrackSourceState.available ||
              target != null &&
                  s.stateOfInstall(target) != TrackSourceState.available) {
            return null;
          }
          return (name: target == null ? null : s.nameOf(target));
        }),
      );
    });
