import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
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
/// is a cloud one, or all are songs of one plugin; it gets every id and picks
/// its own. [infos] when the caller already has the tracks.
Future<List<MenuItemSpec>> loadKeepRows(
  ProviderContainer container,
  MenuEnv env,
  List<TrackId> ids, {
  Iterable<TrackInfo>? infos,
  String? kind,
  String? key,
  String? title,
}) async {
  if (ids.isEmpty) return const [];
  return _portRows(container, env.l10n.localeName, env.optionalLimit, () async {
    final tracks = infos ?? await container.read(trackRowLoaderProvider)(ids);
    final installs = {for (final t in tracks) t.remote?.installId};
    final installId = installs.length == 1 ? installs.single : null;
    if (installId == null && !tracks.any(isCloudTrack)) return null;
    return KeepTarget(
      installId: installId,
      trackIds: [
        for (final id in {...ids}) id.value,
      ],
      kind: kind,
      key: key,
      title: title,
    );
  });
}

/// The same rows for something browsed on a server, whose songs may have no
/// row yet: [loadIds] makes them once a row is chosen. [readIds] only reads
/// the rows there already are, and only when there is an extension.
Future<List<MenuItemSpec>> loadBrowsedKeepRows(
  ProviderContainer container,
  AppLocalizations l10n, {
  required Future<List<int>?> Function() loadIds,
  Future<List<int>> Function()? readIds,
  String? kind,
  String? key,
  String? title,
  String? installId,
}) => _portRows(
  container,
  l10n.localeName,
  null,
  () async => KeepTarget(
    trackIds: await readIds?.call() ?? const [],
    kind: kind,
    key: key,
    title: title,
    installId: installId,
    loadIds: loadIds,
  ),
);

/// Asks the port about [target] (null = nothing to ask about). A port that is
/// slow or fails adds no row.
Future<List<MenuItemSpec>> _portRows(
  ProviderContainer container,
  String localeName,
  Duration? limit,
  Future<KeepTarget?> Function() target,
) async {
  final menuRows = container.read(localCopiesUiProvider)?.menuRows;
  if (menuRows == null) return const [];
  Future<List<KeepRow>> ask() async {
    final asked = await target();
    if (asked == null) return const [];
    return menuRows(asked, Locale(localeName));
  }

  try {
    // One limit for both reads: the menu waits this long at most.
    final rows = await ask().timeout(limit ?? _keepWait);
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
