import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';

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
      "export 'src/library/ui/info/song_info_formats.dart' show formatBytes;",
      "export 'src/platform/domain/network_cost.dart';",
      "export 'src/platform/state/network_cost_provider.dart' show networkCostProvider;",
      "export 'src/playback/domain/track_bytes.dart';",
      "export 'src/playback/state/playback_data_providers.dart' show trackBytesProvider;",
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
    expect(formatBytes(0), isNotEmpty);
  });

  test('an extension reaches what it draws the three places with', () {
    expect(<Type>[
      AlbumSummary,
      AlbumTile,
      DayHeaderBar,
      HistoryLineMetrics,
      HomeCardKind,
      HomeShelf,
      LibraryLocations,
      LibraryTab,
      PlayContext,
      PlayShuffleButtons,
      PlaylistSummary,
      PlaylistTile,
      SelectionInsetSliver,
      SongTile,
      TrackId,
      TrackInfo,
    ], isNotEmpty);
    expect(homeStoreProvider, isNotNull);
    expect(playlistsProvider, isNotNull);
    expect(historyDayLabel, isNotNull);
    expect(libraryGutter, isNotNull);
    expect(libraryRowGutter, isNotNull);
    expect(libraryBarGutter, isNotNull);
    expect(librarySettingsOfflineLocation, '/settings/library?section=offline');
  });
}
