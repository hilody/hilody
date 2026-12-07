import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/plugins/state/remote_sources_provider.dart';

/// An online song of plugin [install] (English sample title).
TrackInfo onlineSong({
  int id = 1,
  String install = 'inst-1',
  String title = 'Shape of You',
  String artist = 'Ed Sheeran',
  String? album = 'Divide',
}) => TrackInfo(
  id: TrackId(id),
  title: title,
  artist: artist,
  album: album,
  status: TrackAvailability.remote,
  relPath: 'r$id',
  durationMs: 233000,
  remote: RemoteTrackInfo(sourceId: 1, installId: install, locator: 'r$id'),
);

/// A local song.
TrackInfo localSong({int id = 2, String title = 'Blinding Lights'}) =>
    TrackInfo(
      id: TrackId(id),
      title: title,
      artist: 'The Weeknd',
      album: 'After Hours',
      status: TrackAvailability.present,
      relPath: 'a/$id.mp3',
      durationMs: 200000,
    );

RemoteSourceEntry sourceEntry(
  String name, {
  bool live = true,
  bool locked = false,
}) => RemoteSourceEntry(name: name, live: live, account: null, locked: locked);

/// Install `inst-1`: live, removed, or locked.
RemoteSources availableSources() => RemoteSources({
  'inst-1': sourceEntry('Audius'),
  'inst-2': sourceEntry('ZingMP3'),
});
RemoteSources removedSources() => RemoteSources({
  'inst-1': sourceEntry('Audius', live: false),
  'inst-2': sourceEntry('ZingMP3'),
});
RemoteSources lockedSources() => RemoteSources({
  'inst-1': sourceEntry('Audius', locked: true),
  'inst-2': sourceEntry('ZingMP3'),
});

/// The source state a test changes while a screen is open.
class TestSources extends Notifier<RemoteSources> {
  @override
  RemoteSources build() => availableSources();

  void set(RemoteSources next) => state = next;
}

final testSourcesProvider = NotifierProvider<TestSources, RemoteSources>(
  TestSources.new,
);

/// Makes `remoteSourcesProvider` follow [testSourcesProvider].
List<Override> blockedSourceOverrides() => [
  remoteSourcesProvider.overrideWith((ref) => ref.watch(testSourcesProvider)),
];
