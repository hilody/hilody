import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../database/state/database_providers.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../foundation/async/serial_chain.dart';
import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../data/scan/library_passes.dart';
import '../../domain/scan/album_grouping.dart';

final _log = Logger('library.scan');

bool _bool(Object? json) {
  if (json is bool) return json;
  throw FormatException('not a bool: $json');
}

/// `library.album_by_album_artist`: group albums by album artist (and resolve
/// untagged folder compilations). Off merges tracks with the same album title.
final Setting<bool> albumByAlbumArtistSetting = Setting(
  'library.album_by_album_artist',
  true,
  decode: _bool,
  encode: (v) => v,
);

/// `library.album_by_year`: separate albums with the same title and artist
/// when their release years differ.
final Setting<bool> albumByYearSetting = Setting(
  'library.album_by_year',
  false,
  decode: _bool,
  encode: (v) => v,
);

final albumByAlbumArtistProvider = settingNotifierProvider(
  albumByAlbumArtistSetting,
);
final albumByYearProvider = settingNotifierProvider(albumByYearSetting);

/// Current album grouping rules. Not included in `LibraryReadRules` or its
/// fingerprint: toggling these runs [runLibraryPasses] over stored columns
/// without re-reading tags from disk.
final currentAlbumGroupingProvider = Provider<AlbumGrouping>(
  (ref) => AlbumGrouping(
    byAlbumArtist: ref.watch(albumByAlbumArtistProvider),
    byYear: ref.watch(albumByYearProvider),
    songsDirectlyKinds: _songsDirectlyKinds(ref),
  ),
);

Set<String> _songsDirectlyKinds(Ref ref) {
  try {
    return {
      for (final entry in ref.watch(extensionRegistryProvider).cloudSources)
        if (entry.source.traits.songsDirectlyInFolder) entry.source.kind,
    };
  } on Object {
    // No registry (a container that only reads the settings): no such source.
    return const {};
  }
}

/// Runs [runLibraryPasses] one at a time, reading the latest [AlbumGrouping]
/// when each run starts.
class AlbumGroupingRunner {
  AlbumGroupingRunner({required this.db, required this.grouping});

  final AppDatabase db;
  final AlbumGrouping Function() grouping;
  final SerialChain _chain = SerialChain();

  Future<void> run({Set<String>? baseTitleKeys}) => _chain.run(
    () => runLibraryPasses(
      db,
      grouping: grouping(),
      baseTitleKeys: baseTitleKeys,
    ),
  );
}

final albumGroupingRunnerProvider = Provider<AlbumGroupingRunner>(
  (ref) => AlbumGroupingRunner(
    db: ref.watch(appDatabaseProvider),
    grouping: () => ref.read(currentAlbumGroupingProvider),
  ),
);

/// Registers the listener that re-runs [runLibraryPasses] over the whole
/// library whenever `library.album_by_album_artist` or `library.album_by_year`
/// changes. Called by `scanControllerProvider`.
void listenAlbumGrouping(Ref ref, AlbumGroupingRunner runner) {
  ref.listen<AlbumGrouping>(currentAlbumGroupingProvider, (previous, next) {
    if (previous == next) return;
    runner.run().catchError((Object e, StackTrace st) {
      _log.warning('album grouping pass failed', e, st);
    });
  });
}
