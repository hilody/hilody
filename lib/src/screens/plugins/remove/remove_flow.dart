import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/install_ops.dart';
import '../../../plugins/state/plugin_run_info_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart'
    show PluginConfigStatus, pluginConfigStatusProvider;
import 'remove_plugin_dialog.dart';

final _log = Logger('screens.plugins.remove');

/// Asks, removes plugin [installId], and says how it went ("Đã gỡ {tên}" /
/// "Không gỡ được {tên}"). Always asked; the dialog shows the size of the
/// plugin's own storage and, for a lyrics plugin, the lyrics saved from it.
/// [onBeforeRemove] runs after the user confirmed and before the delete
/// starts: the plugin page uses it to go blank while its files go. True when
/// the plugin is gone.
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
  final RemovePreview? preview;
  try {
    preview = await ops.removePreview(installId);
  } on Object catch (error) {
    _log.warning('Remove preview failed: ${error.runtimeType}');
    showAppSnackBarOn(messenger, l10n.libraryActionFailed);
    return false;
  }
  if (preview == null || !context.mounted) return false;
  final storageBytes = await _readOr(
    container.read(pluginStorageBytesProvider(installId).future),
    0,
  );
  // A music source with a `music.lyrics` script keeps saved lyrics too.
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
  if (!context.mounted) return false;
  final confirmed = await confirmAction(
    context,
    title: l10n.pluginsRemoveTitle(preview.name),
    details: RemovePluginDetails(
      preview: preview,
      // reuse-ok: byte-size: the sentence has its own KB
      storageKb: (storageBytes / 1024).ceil(),
      savedLyrics: saved.count,
      keepsLyrics: savesLyrics,
    ),
    confirmLabel: l10n.pluginsRemoveConfirm,
    destructive: true,
  );
  if (!confirmed) return false;
  onBeforeRemove?.call();
  final result = await ops.remove(installId);
  final gone =
      result == RemoveResult.removed || result == RemoveResult.alreadyRemoved;
  showAppSnackBarOn(
    messenger,
    gone
        ? l10n.pluginsRemoved(preview.name)
        : l10n.pluginsRemoveFailed(preview.name),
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
