import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../database/state/database_providers.dart';
import '../../../database/tables.dart';
import '../../../platform/state/platform_providers.dart';
import '../../data/skins/skin_asset_decoder.dart';
import '../../data/skins/skin_files.dart';
import '../../data/skins/skin_rows.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../plugin_store_providers.dart';

final _log = Logger('skin_store');

final skinRowsProvider = Provider<SkinRows>(
  (ref) => SkinRows(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(pluginClockProvider),
  ),
);

final skinFilesProvider = Provider<SkinFiles>(
  (ref) => SkinFiles(
    ref.watch(appPathsProvider).dataDir,
    clock: ref.watch(pluginClockProvider),
  ),
);

/// SKINDEC install-time asset decoder (D7). Tests may override this.
final skinAssetDecoderProvider = Provider<SkinAssetDecoder>(
  (ref) => const FlutterSkinAssetDecoder(),
);

Stream<T> _loggedSkinStream<T>(Stream<T> source, String what) =>
    source.transform(
      StreamTransformer<T, T>.fromHandlers(
        handleError: (error, stack, sink) {
          _log.warning('Reading $what failed: ${error.runtimeType}');
          sink.addError(error, stack);
        },
      ),
    );

/// Every live installed skin row, oldest install first.
final installedSkinRowsProvider = StreamProvider<List<SkinRow>>(
  (ref) => _loggedSkinStream(ref.watch(skinRowsProvider).watchLive(), 'skins'),
);

/// One live installed skin row by install id; null when absent or removed.
final installedSkinRowProvider = Provider.autoDispose
    .family<AsyncValue<SkinRow?>, String>(
      (ref, installId) => ref
          .watch(installedSkinRowsProvider)
          .whenData(
            (rows) => rows.where((r) => r.installId == installId).firstOrNull,
          ),
    );

Duration? _noRetry(int count, Object error) => null;

/// Reads one asset file of an installed skin package folder.
final skinAssetProvider = FutureProvider.autoDispose
    .family<Uint8List?, ({String installId, String packageDir, String name})>(
      (ref, key) => ref
          .watch(skinFilesProvider)
          .readAssetAt(key.installId, key.packageDir, key.name),
      retry: _noRetry,
    );

/// Reads the installed seekbar preview image of a live skin from its folder.
final skinInstalledPreviewProvider = FutureProvider.autoDispose
    .family<Uint8List?, ({String installId, bool dark, String part})>((
      ref,
      key,
    ) async {
      final row = ref.watch(installedSkinRowProvider(key.installId)).value;
      if (row == null) return null;
      final manifest = ref.watch(skinRowsProvider).manifestOf(row);
      if (manifest == null) return null;
      return ref
          .watch(skinFilesProvider)
          .readSeekbarPreview(row, manifest, dark: key.dark, part: key.part);
    }, retry: _noRetry);
