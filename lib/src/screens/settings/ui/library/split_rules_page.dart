import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/scan/artist_split.dart';
import '../../../../library/domain/scan/read_rules.dart';
import '../../../../library/domain/scan/split_rules_file.dart';
import '../../../../library/state/scan/split_rules_editor.dart';
import '../../../../platform/state/settings_providers.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'artist_split_example.dart';
import 'split_rules_menu.dart';

/// Keep-whole lists above this size collapse to avoid frame drops on phones.
const int keepWholeCollapseAt = 50;

/// A word entry shows its spaces as `␣`; a symbol entry is shown as it is.
String _displaySeparator(String entry) =>
    isWordSeparator(entry) ? '␣$entry␣' : entry;

/// Configuration for [SplitRulesPage], shared by Split artists and Split genres.
class SplitRulesPageConfig {
  const SplitRulesPageConfig({
    required this.scope,
    required this.title,
    required this.intro,
    required this.example,
    required this.exampleNote,
    required this.separatorInputHint,
    required this.keepHint,
    required this.keepInputHint,
    required this.noSeparatorsNote,
    required this.resetToSummary,
    required this.resetTitle,
    required this.resetBody,
    required this.addedGroupHint,
    required this.suggestions,
    required this.groupWarningEntries,
    required this.separatorsProvider,
    required this.keepWholeProvider,
    required this.defaultSeparators,
    required this.defaultKeepWhole,
    required this.compiledRules,
  });

  final SplitRulesScope scope;
  final String title;
  final String intro;
  final String example;
  final String exampleNote;
  final String separatorInputHint;
  final String keepHint;
  final String keepInputHint;
  final String noSeparatorsNote;
  final String resetToSummary;
  final String resetTitle;
  final String resetBody;
  final String Function(String value) addedGroupHint;
  final List<String> suggestions;
  final Set<String> groupWarningEntries;
  final NotifierProvider<SettingNotifier<List<String>>, List<String>>
  separatorsProvider;
  final NotifierProvider<SettingNotifier<List<String>>, List<String>>
  keepWholeProvider;
  final List<String> defaultSeparators;
  final List<String> defaultKeepWhole;
  final ArtistSplitRules compiledRules;
}

/// Shared Settings › Library › Split artists / Split genres page.
class SplitRulesPage extends ConsumerWidget {
  const SplitRulesPage({super.key, required this.config});

  final SplitRulesPageConfig config;

  String _problem(
    AppLocalizations l10n,
    SplitEntryProblem p, {
    required bool isSeparator,
  }) => switch (p) {
    SplitEntryProblem.empty => l10n.settingsArtistSplitErrEmpty,
    SplitEntryProblem.duplicate => l10n.settingsArtistSplitErrDuplicate,
    SplitEntryProblem.tooLong => l10n.settingsArtistSplitErrTooLong(
      maxSplitEntryLength,
    ),
    SplitEntryProblem.listFull => l10n.settingsArtistSplitErrFull(
      isSeparator ? maxSplitSeparators : maxKeepWholeEntries,
    ),
  };

  SplitRulesPatch _patch({List<String>? separators, List<String>? keepWhole}) =>
      config.scope == SplitRulesScope.artist
      ? SplitRulesPatch(
          artistSeparators: separators,
          artistKeepWhole: keepWhole,
        )
      : SplitRulesPatch(genreSeparators: separators, genreKeepWhole: keepWhole);

  /// Adds [raw] to the separator or keep-whole list; returns an error string
  /// when refused.
  String? _add(
    WidgetRef ref,
    AppLocalizations l10n,
    NotifierProvider<SettingNotifier<List<String>>, List<String>> provider, {
    required String Function(String, {Iterable<String> existing}) clean,
    required bool isSeparator,
    required String raw,
  }) {
    final current = ref.read(provider);
    final String entry;
    try {
      entry = clean(raw, existing: current);
    } on SplitEntryException catch (e) {
      return _problem(l10n, e.problem, isSeparator: isSeparator);
    }
    final next = [...current, entry];
    unawaited(
      ref
          .read(splitRulesEditorProvider)
          .apply(
            isSeparator ? _patch(separators: next) : _patch(keepWhole: next),
          ),
    );
    final warnGroup = isSeparator && config.groupWarningEntries.contains(entry);
    showAppSnackBar(
      ref.context,
      warnGroup
          ? config.addedGroupHint(entry)
          : l10n.settingsArtistSplitAdded(entry),
    );
    return null;
  }

  void _remove(
    WidgetRef ref,
    AppLocalizations l10n,
    NotifierProvider<SettingNotifier<List<String>>, List<String>> provider,
    String entry, {
    required bool isSeparator,
  }) {
    final current = ref.read(provider);
    final next = [
      for (final e in current)
        if (e != entry) e,
    ];
    unawaited(
      ref
          .read(splitRulesEditorProvider)
          .apply(
            isSeparator ? _patch(separators: next) : _patch(keepWhole: next),
          ),
    );
    showAppSnackBar(ref.context, l10n.settingsArtistSplitRemoved(entry));
  }

  Future<void> _reset(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) async {
    // Capture handles before opening the dialog.
    final editor = ref.read(splitRulesEditorProvider);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await confirmAction(
      context,
      title: config.resetTitle,
      message: config.resetBody,
      confirmLabel: l10n.settingsArtistSplitResetConfirm,
    );
    if (!ok) return;
    await editor.apply(
      _patch(
        separators: config.defaultSeparators,
        keepWhole: config.defaultKeepWhole,
      ),
    );
    showAppSnackBarOn(messenger, l10n.settingsArtistSplitRestored);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final separators = ref.watch(config.separatorsProvider);
    final keep = ref.watch(config.keepWholeProvider);
    final isDefault =
        listEquals(separators, config.defaultSeparators) &&
        listEquals(keep, config.defaultKeepWhole);
    return SettingsScaffold(
      title: config.title,
      parentPath: SettingsPaths.library,
      actions: [
        ViaKeyboardTracker(
          builder: (buttonContext, viaKeyboard) => KIconButton(
            // reuse-ok: more-button: page header padding; KMoreButton's would change the height
            icon: KIcons.moreVert,
            tooltip: l10n.settingsSplitMenuTooltip,
            onPressed: () => unawaited(
              showSplitRulesMenu(
                buttonContext,
                scope: config.scope,
                viaKeyboard: viaKeyboard(),
              ),
            ),
          ),
        ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
          child: Text(
            config.intro,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        SplitExampleCard(
          example: config.example,
          rules: config.compiledRules,
          note: config.exampleNote,
        ),
        SetupSection(
          title: Text(l10n.settingsArtistSplitSeparators),
          hint: l10n.settingsArtistSplitSeparatorsHint,
          hintTooltip: l10n.settingsSectionHintTooltip(
            l10n.settingsArtistSplitSeparators,
          ),
          hintTitle: l10n.settingsArtistSplitSeparators,
          children: [
            Padding(
              padding: const EdgeInsets.all(KSpace.x4),
              child: KChipEditor(
                values: separators,
                suggestions: config.suggestions,
                display: _displaySeparator,
                inputHint: config.separatorInputHint,
                addLabel: l10n.settingsArtistSplitAdd,
                emptyNote: config.noSeparatorsNote,
                removeTooltip: l10n.settingsArtistSplitRemove,
                onAdd: (raw) => _add(
                  ref,
                  l10n,
                  config.separatorsProvider,
                  clean: cleanSeparator,
                  isSeparator: true,
                  raw: raw,
                ),
                onRemove: (v) => _remove(
                  ref,
                  l10n,
                  config.separatorsProvider,
                  v,
                  isSeparator: true,
                ),
              ),
            ),
          ],
        ),
        SetupSection(
          title: Text(l10n.settingsArtistSplitKeep),
          hint: config.keepHint,
          hintTooltip: l10n.settingsSectionHintTooltip(
            l10n.settingsArtistSplitKeep,
          ),
          hintTitle: l10n.settingsArtistSplitKeep,
          children: [
            Padding(
              padding: const EdgeInsets.all(KSpace.x4),
              child: KChipEditor(
                values: keep,
                inputHint: config.keepInputHint,
                addLabel: l10n.settingsArtistSplitAdd,
                removeTooltip: l10n.settingsArtistSplitRemove,
                collapseAt: keepWholeCollapseAt,
                showMoreLabel: l10n.settingsSplitShowMore,
                showLessLabel: l10n.settingsSplitShowLess,
                onAdd: (raw) => _add(
                  ref,
                  l10n,
                  config.keepWholeProvider,
                  clean: cleanKeepWhole,
                  isSeparator: false,
                  raw: raw,
                ),
                onRemove: (v) => _remove(
                  ref,
                  l10n,
                  config.keepWholeProvider,
                  v,
                  isSeparator: false,
                ),
              ),
            ),
          ],
        ),
        SetupCard(
          children: [
            MergeSemantics(
              child: Semantics(
                button: true,
                enabled: !isDefault,
                child: SetupRowFrame(
                  leading: const Icon(KIcons.reset),
                  title: Text(l10n.settingsArtistSplitReset),
                  subtitle: Text(
                    isDefault
                        ? l10n.settingsArtistSplitResetIsDefault
                        : config.resetToSummary,
                  ),
                  enabled: !isDefault,
                  onTap: () => _reset(context, ref, l10n),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
