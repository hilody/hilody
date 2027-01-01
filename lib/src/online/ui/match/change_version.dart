import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/state/play/play_requests.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/match/play_candidate.dart';
import '../../domain/match/play_result.dart';
import '../../state/match/match_states.dart';
import 'choose_version_sheet.dart';
import 'playable_ids.dart';

final _log = Logger('online.match');

/// "Chọn bản…" / "Đổi bản…" of a song menu; [from] is where the version in use
/// plays from, null before there is one.
MenuItemSpec versionMenuRow(
  AppLocalizations l10n, {
  required String? from,
  required Future<void> Function(BuildContext context) open,
}) => MenuItemSpec(
  MenuItemId.version,
  icon: KIcons.compare,
  title: from == null ? l10n.onlineMatchChooseRow : l10n.onlineMatchChangeRow,
  subtitle: from == null
      ? l10n.onlineMatchLookHint
      : l10n.onlineMatchInUse(from),
  action: MenuAction.run(open),
);

/// Opens the sheet for the view-only song [key]; the picked version is
/// remembered and plays now. Picking the one in use only closes the sheet.
Future<void> changeVersion(
  ProviderContainer container,
  BuildContext context,
  PlayKey key,
  WantedSong wanted,
) async {
  final l10n = AppLocalizations.of(context);
  // The menu that asked is closing: the sheet opens on the root.
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.maybeOf(navigator.context);
  try {
    final before = await container.read(playMatchStoreProvider).matchedOf(key);
    if (!navigator.mounted) return;
    // The entry the sheet opens over is the one swapped, even when the queue
    // has moved on by the time of the pick.
    final playing = container.read(nowPlayingProvider).value;
    final replacing = before != null && playing?.trackId == before.track
        ? playing?.entryId
        : null;
    final entry = container.read(matchControllerProvider)[key];
    final pending = entry is MatchPending ? entry : null;
    bool isCurrent(PlayVersion version) =>
        before != null &&
        switch (version) {
          LibraryVersion(:final info) => info.id == before.track,
          SourceVersion(:final installId, :final card) =>
            installId == before.targetInstall && card.id == before.targetItemId,
        };
    final picked = await showChooseVersionSheet(
      navigator.context,
      wanted: wanted,
      change: before != null,
      search: before == null && pending == null,
      versions: pending?.versions ?? const [],
      failed: pending?.failed ?? const {},
      isCurrent: isCurrent,
    );
    if (picked == null || isCurrent(picked)) return;
    final requests = container.read(playRequestsProvider.notifier);
    final overrules = container.read(playOverrulesProvider);
    // reuse-ok: play-request: contract site: number at the pick, isNewest right before playNow
    final request = requests.begin();
    final overruled = overrules.value;
    final track = await container
        .read(matchControllerProvider.notifier)
        .remember(key, picked);
    // Something else was started while it was written: only remembered.
    if (track == null ||
        !requests.isNewest(request) ||
        overrules.value != overruled) {
      return;
    }
    container.read(startedSongsProvider)[track] = (key: key, wanted: wanted);
    await container.read(playNowProvider)(track, replacing: replacing);
  } on Object catch (e) {
    _log.warning('changing the version failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryPlayFailed);
    }
  }
}

/// What the Now Playing menu adds for [info] when it is the version of a
/// view-only source's song: the header line and the "Đổi bản…" row. Null for
/// every other song.
Future<({String headerNote, MenuItemSpec row})?> playingVersionMenu(
  ProviderContainer container,
  AppLocalizations l10n,
  TrackInfo info,
) async {
  try {
    final store = container.read(playMatchStoreProvider);
    final started = container.read(startedSongsProvider)[info.id];
    var match = started == null ? null : await store.matchedOf(started.key);
    final known = match?.track == info.id ? started : null;
    // The row also serves a blocked song of a source that plays: only a
    // view-only one counts, whichever was remembered last.
    final keys = known != null ? [known.key] : await store.songOf(info.id);
    final rows = container.read(pluginRowsProvider);
    PlayKey? viewOnly;
    var sourceName = '';
    for (final key in keys.take(1)) {
      final source = await rows.liveById(key.installId);
      if (source == null) continue;
      final manifest = rows.manifestOf(source);
      if (manifest == null ||
          OnlineCapabilities.fromScripts(manifest.scripts.keys).plays) {
        continue;
      }
      viewOnly = key;
      sourceName = source.name;
      break;
    }
    final key = viewOnly;
    if (key == null) return null;
    if (known == null) match = await store.matchedOf(key);
    if (match == null) return null;
    final from = versionPlaceName(container, l10n, match.targetInstall);
    final wanted =
        known?.wanted ??
        WantedSong(
          title: info.title,
          artist: info.artist ?? '',
          album: info.album ?? '',
          durationMs: info.durationMs,
        );
    return (
      headerNote: l10n.onlineMatchHeadFrom(sourceName, from),
      row: versionMenuRow(
        l10n,
        from: from,
        open: (context) => changeVersion(container, context, key, wanted),
      ),
    );
  } on Object catch (e) {
    // The menu opens without the row.
    _log.warning('reading the version of a song failed: ${e.runtimeType}');
    return null;
  }
}
