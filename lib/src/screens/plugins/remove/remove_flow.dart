import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/domain/plugin_style_origin.dart';
import '../../../playback/domain/seek_bar_style.dart';
import '../../../playback/domain/seek_style_choice.dart';
import '../../../playback/state/seek_bar_style_provider.dart';
import '../../../playback/state/seek_plugin_use_provider.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/install_ops.dart';
import '../../../plugins/state/plugin_run_info_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart'
    show PluginConfigStatus, pluginConfigStatusProvider;
import 'remove_plugin_dialog.dart';

final _log = Logger('plugin_remove');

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
      seekNote: seekUse == null ? null : _seekNote(l10n, seekUse),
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
    note = _seekNote(l10n, await _resetSeekSettings(container, installId));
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

/// "Thanh tua về Vạch." / "★ về Thanh phẳng." / both on one line; null when
/// the plugin is not in use.
String? _seekNote(AppLocalizations l10n, SeekPluginUse use) {
  final parts = [
    if (use.chosen) l10n.pluginsRemoveSeekBars,
    if (use.fallback) l10n.pluginsRemoveSeekStar,
  ];
  return parts.isEmpty ? null : parts.join(' ');
}

/// After the plugin is gone: puts Vạch / Thanh phẳng where the settings name
/// it, then drops its tuning entry. Each setting is read again right before
/// its own write, so an edit made while an earlier write saves is kept.
/// Returns what was actually written (the toast says only that); a failed
/// write is logged and the next one still runs: the resolver stands in for a
/// missing plugin anyway.
Future<SeekPluginUse> _resetSeekSettings(
  ProviderContainer container,
  String installId,
) async {
  Future<bool> attempt(String what, Future<void> Function() write) async {
    try {
      await write();
      return true;
    } on Object catch (e) {
      _log.warning('Could not reset $what after a seek bar plugin removal: $e');
      return false;
    }
  }

  var chosen = false;
  var fallback = false;
  if (container.refresh(seekPluginUseProvider(installId)).chosen) {
    chosen = await attempt(
      'the style',
      () => container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.bars)),
    );
  }
  if (container.refresh(seekPluginUseProvider(installId)).fallback) {
    fallback = await attempt(
      'the fallback',
      () => container
          .read(seekFallbackChoiceProvider.notifier)
          .set(const BuiltinFallback(SeekBarFallback.flat)),
    );
  }
  await attempt(
    'the tuning',
    () => container
        .read(seekStyleTuningProvider.notifier)
        .update((t) => t.withoutStyle(PluginStyleOrigin.tuningId(installId))),
  );
  return SeekPluginUse(chosen: chosen, fallback: fallback);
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
