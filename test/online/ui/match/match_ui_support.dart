import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/foundation.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/queue_state.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../support/fake_playback_commands.dart';
import '../../../support/memory_settings_store.dart';
import '../../match/match_fakes.dart';

export '../../../support/fake_playback_commands.dart';
export '../../match/match_fakes.dart';

export 'package:hilody/src/online/state/source/playing_sources_provider.dart';

export '../source/source_page_support.dart';

const viewOnly = OnlineCapabilities(plays: false);

/// A fake player owns no queue, so nothing is appended to it.
final PlayQueue noPlayQueue = (
  context: () => null,
  state: () => const QueueState(),
  changes: () => const Stream.empty(),
  pauses: () => 0,
);

/// The install `yt` is named YouTube.
final remoteYouTube = RemoteSources({
  'yt': const RemoteSourceEntry(
    name: 'YouTube',
    live: true,
    account: null,
    locked: false,
  ),
});

/// A view-only source page (`audius`) over a fake matcher and player.
List<Override> matchOverrides(
  FakeMatcher matcher,
  FakePlaybackCommands commands, {
  Map<String, MatchedTrack> matched = const {},
  MemorySettingsStore? settings,
  List<String> sources = const ['yt'],
  PlayQueue? queue,
}) => [
  onlineCapabilitiesProvider('audius').overrideWithValue(viewOnly),
  matchedTracksProvider('audius').overrideWith((ref) => Stream.value(matched)),
  playMatcherProvider.overrideWithValue(matcher),
  playbackCommandsProvider.overrideWithValue(commands),
  playOverrulesProvider.overrideWithValue(ValueNotifier(0)),
  playQueueProvider.overrideWithValue(queue ?? noPlayQueue),
  playingSourcesProvider.overrideWithValue(
    AsyncData([for (final id in sources) playingRow(id)]),
  ),
  remoteSourcesProvider.overrideWithValue(remoteYouTube),
  settingsStoreProvider.overrideWithValue(settings ?? MemorySettingsStore()),
  onlineFavoriteLocatorsProvider.overrideWith(
    (ref, installId) => Stream.value(const <String>{}),
  ),
];
