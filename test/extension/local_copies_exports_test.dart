import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody_source_api/hilody_source_api.dart'
    show SourceStreamResponse;

void main() {
  test('the local copy export group is complete', () {
    final lines = File('lib/hilody.dart').readAsLinesSync();
    final group = lines
        .skipWhile((l) => !l.startsWith('// Local copies of remote tracks:'))
        .takeWhile((l) => l.isNotEmpty)
        .join(' ');
    final exports = [
      for (final m in RegExp(r'export\s[^;]*;').allMatches(group))
        m[0]!.replaceAll(RegExp(r'\s+'), ' '),
    ];
    expect(exports, [
      "export 'src/extension/domain/local_copies.dart';",
      "export 'src/foundation/async/cancel_token.dart';",
      "export 'src/library/data/cloud/playback/cloud_track_bytes.dart' show acceptTrackBody;",
      "export 'src/library/ui/info/song_info_formats.dart' show formatBytes;",
      "export 'src/platform/domain/network_cost.dart';",
      "export 'src/platform/state/network_cost_provider.dart' show networkCostProvider;",
      "export 'src/playback/domain/track_bytes.dart';",
      "export 'src/playback/state/playback_data_providers.dart' show baseTrackBytesProvider, trackBytesProvider;",
    ]);
  });

  test('an extension reaches the whole contract through the package', () {
    expect(<Type>[
      LocalCopies,
      LocalCopyFile,
      LocalCopiesUi,
      KeepTarget,
      KeepRow,
      AppStartHook,
      TrackBytes,
      TrackBody,
      TrackBytesRefused,
      TrackBytesFailure,
      CancelToken,
      NetworkCost,
      NetworkCostLevel,
    ], isNotEmpty);
    expect(localCopiesDirName, 'offline');
    expect(trackBytesProvider, isNotNull);
    expect(networkCostProvider, isNotNull);
    expect(formatBytes(0, 'en'), isNotEmpty);
  });

  test('an override of the base provider is what callers get', () {
    const base = NoTrackBytes();
    final container = ProviderContainer(
      overrides: [baseTrackBytesProvider.overrideWithValue(base)],
    );
    addTearDown(container.dispose);
    expect(container.read(trackBytesProvider), same(base));
  });

  test('an extension reaches the search and the rows of plugin songs', () {
    expect(<Type>[
      StreamingRunClient,
      OnlineTrackWriter,
      OnlineWriteRefused,
      OnlineCard,
      OnlineCardKind,
      CardRef,
      PageRead,
      StreamRead,
      StreamPlayable,
      StreamUnsupported,
      StreamAnswer,
      OnlineResult<void>,
      OnlineOk<void>,
      OnlineFailed<void>,
      OnlineFailure,
      OnlineFailureKind,
      RunCancel,
    ], isNotEmpty);
    expect(streamingRunClientProvider, isNotNull);
    expect(onlineTrackWriterProvider, isNotNull);
  });

  test('an extension opens its bytes with the checks of the app', () async {
    var given = 0;
    final opened = await acceptTrackBody(
      SourceStreamResponse(
        status: 200,
        headers: const {'content-length': '8'},
        body: Stream.value([...'fLaC'.codeUnits, 0, 0, 0, 34]),
        close: () {},
      ),
      start: 0,
      knownSize: null,
      cancel: CancelToken(),
      end: () => given++,
    );
    final body = opened as TrackBody;
    expect((body.format, body.totalBytes), ('flac', 8));
    body.close();
    expect(given, 1);
  });

  test('an extension reaches what it draws the three places with', () {
    expect(<Type>[
      AlbumCard,
      AlbumSummary,
      AlbumTile,
      DayHeaderBar,
      HistoryLineMetrics,
      HomeCardKind,
      HomeShelf,
      LibraryLocations,
      LibraryTab,
      MenuAction,
      MenuHeader,
      MenuImage,
      MenuItemId,
      MenuItemSpec,
      MenuSpec,
      PageLayerScope,
      PlayContext,
      PlayShuffleButtons,
      PlaylistCover,
      PlaylistSummary,
      PlaylistTile,
      SelectionInsetSliver,
      SongGridCard,
      SongTile,
      TrackArt,
      TrackId,
      TrackInfo,
    ], isNotEmpty);
    expect(homeStoreProvider, isNotNull);
    for (final function in <Function>[
      addToPlaylistRow,
      foldDiacritics,
      openMenu,
      playAll,
      shuffleAll,
    ]) {
      expect(function, isNotNull);
    }
    expect(playlistsProvider, isNotNull);
    expect(historyDayLabel, isNotNull);
    expect(libraryGutter, isNotNull);
    expect(libraryRowGutter, isNotNull);
    expect(libraryBarGutter, isNotNull);
    expect(librarySettingsOfflineLocation, '/settings/library?section=offline');
  });
}
