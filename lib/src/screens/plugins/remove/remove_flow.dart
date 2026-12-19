import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/state/seek_plugin_use_provider.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/install_ops.dart';
import '../../../plugins/state/plugin_run_info_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart'
    show PluginConfigStatus, pluginConfigStatusProvider;
import '../../settings/ui/appearance/seek_bar_removal_reset.dart';
import 'remove_plugin_dialog.dart';

/// Asks, removes plugin [installId], and says how it went ("Đã gỡ {tên}" /
/// "Không gỡ được {tên}"). Always asked; the dialog shows the size of the
/// plugin's own storage and, for a lyrics plugin, the lyrics saved from it.
/// [onBeforeRemove] runs after the user confirmed and before the delete
/// starts: the plugin page uses it to go blank while its files go. True when
/// the plugin is gone.
///
/// For a seek bar plugin the dialog and the toast add "Thanh tua về Vạch." /
/// "★ về Thanh phẳng." for the settings that name it; once the remove
/// resolved the settings are read again (the user may have changed them
/// meanwhile) and written style, then ★, then the tuning entry. The flow never
/// navigates: the caller decides where to stand afterwards, and the toast
/// shows on the messenger of [context]. The seek bar settings sheet calls it
/// after closing itself, with the context of the settings page.
///
/// A second call for the same plugin while one still runs (its reads, its
/// dialog, the delete) does nothing and answers false: one dialog at a time
/// per plugin and container, released on every way out.
Future<bool> removePluginFlow(
  BuildContext context,
  InstallOps ops,
  String installId, {
  VoidCallback? onBeforeRemove,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final busy = _running[container] ??= {};
  if (!busy.add(installId)) return false;
  try {
    return await _removeFlow(context, ops, installId, onBeforeRemove);
  } finally {
    busy.remove(installId);
  }
}

/// The plugins whose removal flow runs now, by container.
final _running = Expando<Set<String>>('removePluginFlow');

Future<bool> _removeFlow(
  BuildContext context,
  InstallOps ops,
  String installId,
  VoidCallback? onBeforeRemove,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final preview = await ops.removePreview(installId);
  if (preview == null || !context.mounted) return false;
  final storageBytes = await _readOr(
    container.read(pluginStorageBytesProvider(installId).future),
    0,
  );
  // A music source with a `lyrics` script keeps saved lyrics too.
  final savesLyrics =
      preview.kind == PluginKind.lyrics ||
      (preview.kind == PluginKind.streaming &&
          hasLyricsScript(await _readStatus(container, installId)));
  final saved = savesLyrics
      ? await _readOr(
          container.read(savedLyricsStatsProvider(installId).future),
          SavedLyricsStats.none,
        )
      : SavedLyricsStats.none;
  final seekUse = preview.kind == PluginKind.seekbar
      ? container.read(seekPluginUseProvider(installId))
      : null;
  if (!context.mounted) return false;
  final confirmed = await confirmAction(
    context,
    title: l10n.pluginsRemoveTitle(preview.name),
    details: RemovePluginDetails(
      preview: preview,
      storageKb: (storageBytes / 1024).ceil(),
      savedLyrics: saved.count,
      keepsLyrics: savesLyrics,
      seekNote: seekUse == null
          ? null
          : seekRemovalNote(
              l10n,
              chosen: seekUse.chosen,
              fallback: seekUse.fallback,
            ),
    ),
    confirmLabel: l10n.pluginsRemoveConfirm,
    destructive: true,
  );
  if (!confirmed) return false;
  onBeforeRemove?.call();
  final result = await ops.remove(installId);
  final gone =
      result == RemoveResult.removed || result == RemoveResult.alreadyRemoved;
  String? note;
  if (gone && preview.kind == PluginKind.seekbar) {
    final reset = await resetSeekBarAfterRemoval(
      container,
      installId: installId,
      skin: false,
    );
    note = seekRemovalNote(
      l10n,
      chosen: reset.chosen,
      fallback: reset.fallback,
    );
  }
  showAppSnackBarOn(
    messenger,
    !gone
        ? l10n.pluginsRemoveFailed(preview.name)
        : note == null
        ? l10n.pluginsRemoved(preview.name)
        : l10n.pluginsRemovedNote(preview.name, note),
  );
  return gone;
}

/// The plugin's status once it is read. Nothing may watch the plugin when the
/// removal starts (the store list), so the first value is still loading: the
/// subscription is held until it is not. A failed or slow read gives null (no
/// lyrics line), never a stopped removal.
Future<PluginConfigStatus?> _readStatus(
  ProviderContainer container,
  String installId,
) async {
  final done = Completer<PluginConfigStatus?>();
  final sub = container.listen(pluginConfigStatusProvider(installId), (
    _,
    next,
  ) {
    if (!next.isLoading && !done.isCompleted) done.complete(next.value);
  }, fireImmediately: true);
  try {
    return await done.future.timeout(const Duration(seconds: 3));
  } on Object {
    return null;
  } finally {
    sub.close();
  }
}

/// [read], or [fallback] when it fails: the numbers of the dialog are
/// informative and never stop a remove.
Future<T> _readOr<T>(Future<T> read, T fallback) async {
  try {
    return await read;
  } on Object {
    return fallback;
  }
}
