import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/scan/read_rules.dart';
import '../../../../library/domain/scan/split_rules_file.dart';
import '../../../../library/state/scan/read_rules_settings.dart';
import 'artist_split_example.dart';
import 'split_rules_page.dart';

/// Settings › Library › Split genres: the separators, the genres kept whole
/// and a restore row. Every change re-reads the library in the background.
class GenreSplitPage extends ConsumerWidget {
  const GenreSplitPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final rules = ref.watch(currentReadRulesProvider);
    return SplitRulesPage(
      config: SplitRulesPageConfig(
        scope: SplitRulesScope.genre,
        title: l10n.settingsLibraryGenreSplit,
        intro: l10n.settingsGenreSplitIntro,
        example: genreSplitExample,
        exampleNote: l10n.settingsGenreSplitExampleNote,
        separatorInputHint: l10n.settingsGenreSplitSeparatorInput,
        keepHint: l10n.settingsGenreSplitKeepHint,
        keepInputHint: l10n.settingsGenreSplitKeepInput,
        noSeparatorsNote: l10n.settingsGenreSplitNoSeparators,
        resetToSummary: l10n.settingsGenreSplitResetTo(
          defaultGenreSeparators.length,
          defaultGenreKeepWhole.length,
        ),
        resetTitle: l10n.settingsGenreSplitResetTitle,
        resetBody: l10n.settingsGenreSplitResetBody,
        addedGroupHint: l10n.settingsGenreSplitAddedGroup,
        suggestions: const [',', '&'],
        groupWarningEntries: const {'&'},
        separatorsProvider: genreSeparatorsProvider,
        keepWholeProvider: genreKeepWholeProvider,
        defaultSeparators: defaultGenreSeparators,
        defaultKeepWhole: defaultGenreKeepWhole,
        compiledRules: rules.genreSplit,
      ),
    );
  }
}
