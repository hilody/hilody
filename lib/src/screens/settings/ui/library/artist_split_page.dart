import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/scan/read_rules.dart';
import '../../../../library/domain/scan/split_rules_file.dart';
import '../../../../library/state/scan/read_rules_settings.dart';
import 'artist_split_example.dart';
import 'split_rules_page.dart';

/// Settings › Library › Split artists: the separators, the names kept whole
/// and a restore row. Every change re-reads the library in the background.
class ArtistSplitPage extends ConsumerWidget {
  const ArtistSplitPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final rules = ref.watch(currentReadRulesProvider);
    return SplitRulesPage(
      config: SplitRulesPageConfig(
        scope: SplitRulesScope.artist,
        title: l10n.settingsLibraryArtistSplit,
        intro: l10n.settingsArtistSplitIntro,
        example: artistSplitExample,
        exampleNote: l10n.settingsArtistSplitExampleNote,
        separatorInputHint: l10n.settingsArtistSplitSeparatorInput,
        keepHint: l10n.settingsArtistSplitKeepHint,
        keepInputHint: l10n.settingsArtistSplitKeepInput,
        noSeparatorsNote: l10n.settingsArtistSplitNoSeparators,
        resetToSummary: l10n.settingsArtistSplitResetTo(
          defaultArtistSeparators.length,
          defaultArtistKeepWhole.join(', '),
        ),
        resetTitle: l10n.settingsArtistSplitResetTitle,
        resetBody: l10n.settingsArtistSplitResetBody,
        addedGroupHint: l10n.settingsArtistSplitAddedGroup,
        suggestions: const ['with', ',', '&'],
        groupWarningEntries: const {',', '&'},
        separatorsProvider: artistSeparatorsProvider,
        keepWholeProvider: artistKeepWholeProvider,
        defaultSeparators: defaultArtistSeparators,
        defaultKeepWhole: defaultArtistKeepWhole,
        compiledRules: rules.artistSplit,
      ),
    );
  }
}
