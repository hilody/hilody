import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../foundation/format/time_of_day_text.dart';
import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/online/lyrics_source.dart';
import '../../../../lyrics/domain/online/playing_source_row.dart';
import '../../../../lyrics/state/online/lyrics_sources_provider.dart';
import '../../../../lyrics/state/online/streaming_lyrics_sources_provider.dart';
import '../../../../lyrics/ui/lyrics_settings_link.dart';
import '../../../../lyrics/ui/online/plugin_avatar.dart';
import '../../../../plugins/domain/package/plugin_kind.dart';
import '../../../../plugins/domain/plugin_page_location.dart';
import '../../../../plugins/state/plugin_store_providers.dart'
    show installedPluginsProvider, pluginConfigStatusProvider;

final _log = Logger('settings.lyrics_sources');

/// "Nguồn lời trực tuyến": the row "Nguồn đang phát" and the lyrics plugins in
/// the order the automatic search asks them, each with its switch. Reorder and
/// switches apply at once.
class LyricsSourcesSection extends ConsumerWidget {
  const LyricsSourcesSection({super.key});

  static const double _iconSize = 24;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final loaded = ref.watch(lyricsSourcesLoadedProvider);
    // Until the plugin list is read the list would be just the row, which
    // says nothing true yet.
    final sources = loaded
        ? ref.watch(lyricsSourceListProvider)
        : const <LyricsSource>[];
    final hasStreaming =
        loaded && ref.watch(streamingLyricsSourcesProvider).isNotEmpty;
    // A music source whose manifest is still being read is not "without
    // lyrics" yet: the row says nothing until every one is known.
    final streamingKnown = loaded && _streamingKnown(ref);
    final actions = ref.read(lyricsSourceActionsProvider);
    final on = sources.where((s) => s.enabled).length;
    return SetupSection(
      title: Text(l10n.lyricsSettingsSources),
      subtitle: sources.isEmpty
          ? null
          : Text(l10n.lyricsSettingsSourcesCount(on, sources.length)),
      hint: l10n.lyricsSettingsSourcesHint,
      hintTooltip: l10n.settingsSectionHintTooltip(l10n.lyricsSettingsSources),
      hintTitle: l10n.lyricsSettingsSources,
      children: [
        if (sources.isNotEmpty)
          ReorderableToggleList<String>(
            dragLabel: l10n.lyricsSettingsSourceDrag,
            keepOneOn: false,
            items: [
              for (final s in sources)
                _item(context, l10n, s, hasStreaming, streamingKnown),
            ],
            onReorder: (from, to) => _reorder(actions, sources, from, to),
            onToggle: (id, enabled) =>
                _toggle(actions, context, l10n, sources, id, enabled),
          ),
        SetupAddRow(
          icon: KIcons.add,
          label: Text(l10n.lyricsSettingsAddSource),
          onTap: () => context.push(lyricsPluginStoreLocation),
        ),
      ],
    );
  }

  /// Sends the order on screen with the move applied; the actions merge it
  /// with the list as it is when the write happens.
  Future<void> _reorder(
    LyricsSourceActions actions,
    List<LyricsSource> shown,
    int from,
    int to,
  ) async {
    final ids = [for (final s in shown) s.id];
    ids.insert(to, ids.removeAt(from));
    try {
      await actions.reorder(ids);
    } on Object catch (e, st) {
      _log.warning('saving the source order failed', e, st);
    }
  }

  Future<void> _toggle(
    LyricsSourceActions actions,
    BuildContext context,
    AppLocalizations l10n,
    List<LyricsSource> shown,
    String id,
    bool enabled,
  ) async {
    final source = shown.where((s) => s.id == id).firstOrNull;
    if (source == null) return;
    final name = source.id == playingSourceId
        ? l10n.lyricsSettingsPlayingSource
        : source.name;
    // Taken before the await: the context may be gone when the write ends.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final on = l10n.lyricsSettingsSourceOnToast(name);
    // The playing-source row is only fetched on a tap; plugins are searched.
    final off = source.id == playingSourceId
        ? l10n.lyricsSettingsPlayingSourceOffToast(name)
        : l10n.lyricsSettingsSourceOffToast(name);
    try {
      final changed = await actions.setEnabled(id, enabled);
      if (changed && messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, enabled ? on : off);
      }
    } on Object catch (e, st) {
      // The settings store reports a failing write on the page banner.
      _log.warning('saving the source switch failed', e, st);
    }
  }

  ReorderableToggleItem<String> _item(
    BuildContext context,
    AppLocalizations l10n,
    LyricsSource s,
    bool hasStreaming,
    bool streamingKnown,
  ) {
    if (s.id == playingSourceId) {
      return _playingItem(context, l10n, s, hasStreaming, streamingKnown);
    }
    final base = switch (s.origin) {
      LyricsSourceOrigin.repo => l10n.lyricsSettingsSourceRepo(s.version),
      LyricsSourceOrigin.file => l10n.lyricsSettingsSourceFile(s.version),
      LyricsSourceOrigin.link => l10n.lyricsSettingsSourceLink(s.version),
    };
    final problem = switch (s.problem) {
      null => null,
      SourceProblem.needsConfig => l10n.lyricsSettingsSourceNeedsConfig,
      SourceProblem.broken => l10n.lyricsSettingsSourceBroken,
      SourceProblem.paused => l10n.lyricsSettingsSourcePaused(
        s.pausedUntil == null ? '' : timeOfDayText(s.pausedUntil!),
      ),
    };
    return ReorderableToggleItem<String>(
      value: s.id,
      title: Text(s.name),
      enabled: s.enabled,
      switchLabel: l10n.lyricsSettingsSourceSwitch(s.name),
      leading: PluginAvatar(providerId: s.id, name: s.name, size: _iconSize),
      subtitle: s.enabled ? base : l10n.lyricsSettingsSourceOff(base),
      problem: problem,
      onProblemTap: problem == null
          ? null
          : () => context.push(pluginPageLocation(s.id)),
    );
  }

  /// The row of the plugin that is playing: a generic icon (never a plugin's),
  /// no problem line and no link to a plugin page.
  ReorderableToggleItem<String> _playingItem(
    BuildContext context,
    AppLocalizations l10n,
    LyricsSource s,
    bool hasStreaming,
    bool streamingKnown,
  ) {
    // No plugin name here: only whether some installed source has lyrics.
    final base = hasStreaming
        ? l10n.lyricsSettingsPlayingSourceSub
        : l10n.lyricsSettingsPlayingSourceNone;
    final name = l10n.lyricsSettingsPlayingSource;
    return ReorderableToggleItem<String>(
      value: s.id,
      title: Text(name),
      enabled: s.enabled,
      switchLabel: l10n.lyricsSettingsSourceSwitch(name),
      leading: Icon(
        KIcons.playCircle,
        size: _iconSize,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      subtitle: !streamingKnown
          ? null
          : s.enabled
          ? base
          : l10n.lyricsSettingsPlayingSourceOff(base),
    );
  }

  /// Every installed music source has its status read (loading or not).
  static bool _streamingKnown(WidgetRef ref) {
    final rows = ref.watch(installedPluginsProvider).value;
    if (rows == null) return false;
    for (final row in rows) {
      if (row.kind != PluginKind.streaming.wire) continue;
      if (ref.watch(pluginConfigStatusProvider(row.installId)).isLoading) {
        return false;
      }
    }
    return true;
  }
}
