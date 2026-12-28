import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/time_of_day_text.dart';
import '../../../lyrics/domain/online/lyrics_source.dart';
import '../../../lyrics/state/online/lyrics_sources_provider.dart'
    show lyricsOriginOf;
import '../../../lyrics/state/online/source_problem.dart';
import '../../../plugins/domain/plugin_page_location.dart';
import '../../../plugins/state/plugin_store_providers.dart'
    show installedPluginsProvider;
import '../../../plugins/state/store_ops.dart' show pluginIconProvider;

/// A list of the installed plugins of one job, to look at only: a row opens
/// the plugin page, where it is set up or removed. Rows with a problem come
/// first, then by name; until it is opened a long list shows all of those, and
/// at least [PluginSourceSection.minShown] rows.
class PluginSourceSection extends ConsumerStatefulWidget {
  const PluginSourceSection({
    super.key,
    required this.title,
    required this.hint,
    required this.ids,
    required this.emptyText,
    required this.addLabel,
    required this.addLocation,
  });

  final String title;
  final String hint;

  /// Install ids of the plugins to list; null while they are not known.
  final List<String>? ids;
  final String emptyText;
  final String addLabel;
  final String addLocation;

  /// More sources than this are folded.
  static const maxShown = 5;

  /// A folded list still shows this many.
  static const minShown = 3;

  @override
  ConsumerState<PluginSourceSection> createState() =>
      _PluginSourceSectionState();
}

class _PluginSourceSectionState extends ConsumerState<PluginSourceSection> {
  var _all = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ids = widget.ids;
    final installed = ref.watch(installedPluginsProvider).value;
    final rows = [
      if (installed != null)
        for (final id in ids ?? const <String>[])
          for (final row in installed)
            if (row.installId == id)
              (row: row, problem: ref.watch(sourceProblemProvider(id))),
    ];
    int byProblem(SourceProblem? p) => p == null ? 1 : 0;
    rows.sort((a, b) {
      final first = byProblem(a.problem.$1) - byProblem(b.problem.$1);
      if (first != 0) return first;
      return a.row.name.toLowerCase().compareTo(b.row.name.toLowerCase());
    });
    final problems = rows.where((r) => r.problem.$1 != null).length;
    final long = rows.length > PluginSourceSection.maxShown;
    final shown = long && !_all
        ? rows.take(math.max(problems, PluginSourceSection.minShown))
        : rows;
    final error = Theme.of(context).colorScheme.error;
    return SetupSection(
      title: Text(widget.title),
      subtitle: rows.isEmpty
          ? null
          : Text(
              problems == 0
                  ? l10n.lyricsSettingsSourcesCount(rows.length)
                  : l10n.settingsSourcesCountProblems(rows.length, problems),
            ),
      hint: widget.hint,
      hintTooltip: l10n.settingsSectionHintTooltip(widget.title),
      hintTitle: widget.title,
      children: [
        if (ids == null)
          SetupNote(child: Text(l10n.settingsSourcesLoading))
        else if (rows.isEmpty)
          SetupNote(child: Text(widget.emptyText)),
        for (final (:row, :problem) in shown)
          MergeSemantics(
            key: ValueKey(row.installId),
            child: SetupRowFrame(
              leading: KSourceAvatar(
                label: row.name,
                size: KIconSize.md,
                imageBytes: ref.watch(pluginIconProvider(row.installId)).value,
              ),
              title: Text(row.name),
              subtitle: switch (problem) {
                (null, _) => Text(switch (lyricsOriginOf(row.origin)) {
                  LyricsSourceOrigin.file => l10n.lyricsSettingsSourceFile(
                    row.version,
                  ),
                  LyricsSourceOrigin.link => l10n.lyricsSettingsSourceLink(
                    row.version,
                  ),
                  _ => l10n.lyricsSettingsSourceRepo(row.version),
                }),
                (final kind?, final until) => Text(switch (kind) {
                  SourceProblem.needsConfig =>
                    l10n.lyricsSettingsSourceNeedsConfig,
                  SourceProblem.broken => l10n.lyricsSettingsSourceBroken,
                  SourceProblem.paused => l10n.lyricsSettingsSourcePaused(
                    until == null ? '' : timeOfDayText(until),
                  ),
                }, style: TextStyle(color: error)),
              },
              trailing: const Icon(KIcons.chevronRight),
              onTap: () => context.push(pluginPageLocation(row.installId)),
            ),
          ),
        if (long)
          MergeSemantics(
            child: Semantics(
              expanded: _all,
              child: SetupAddRow(
                icon: _all ? KIcons.expand : KIcons.collapse,
                label: Text(
                  _all
                      ? l10n.settingsSourcesShowLess
                      : l10n.settingsSourcesShowAll(rows.length),
                ),
                onTap: () => setState(() => _all = !_all),
              ),
            ),
          ),
        SetupAddRow(
          icon: KIcons.add,
          label: Text(widget.addLabel),
          onTap: () => context.push(widget.addLocation),
        ),
      ],
    );
  }
}
