import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../extension/state/extension_providers.dart';
import '../../../extension/state/registry_entries.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../state/browse/song_list_providers.dart';
import 'menu_model.dart';

final _log = Logger('library.menu.keep');

/// How long a menu waits for the extension's rows before it opens without them.
const _keepWait = Duration(seconds: 2);

/// A song of a cloud account: not a local file, not a plugin song.
bool isCloudTrack(TrackInfo info) =>
    info.remote == null && info.cloudSourceUid != null;

/// The rows the extension adds to the "save" group for [ids]. Without an
/// extension nothing is read. The port is asked only when at least one track
/// is a cloud one ([hasCloud] when the caller already has the tracks); it
/// gets every id and picks its own. A port that is slow or fails adds no row.
Future<List<MenuItemSpec>> loadKeepRows(
  ProviderContainer container,
  MenuEnv env,
  List<TrackId> ids, {
  bool? hasCloud,
  String? kind,
  String? key,
  String? title,
}) async {
  final menuRows = container.read(localCopiesUiProvider)?.menuRows;
  if (menuRows == null || ids.isEmpty || hasCloud == false) return const [];
  Future<List<KeepRow>> ask() async {
    if (hasCloud == null) {
      final infos = await container.read(trackRowLoaderProvider)(ids);
      if (!infos.any(isCloudTrack)) return const [];
    }
    return menuRows(
      KeepTarget(
        trackIds: [
          for (final id in {...ids}) id.value,
        ],
        kind: kind,
        key: key,
        title: title,
      ),
      Locale(env.l10n.localeName),
    );
  }

  try {
    // One limit for both reads: the menu waits this long at most.
    final rows = await ask().timeout(env.optionalLimit ?? _keepWait);
    return [
      for (final row in rows)
        MenuItemSpec(
          MenuItemId.keepOffline,
          key: row.title,
          icon: row.icon,
          title: row.title,
          enabled: !row.locked,
          pro: row.locked,
          action: MenuAction.run(row.run),
        ),
    ];
  } on Object catch (e) {
    _log.warning('keep rows of a menu failed: ${e.runtimeType}');
    return const [];
  }
}
