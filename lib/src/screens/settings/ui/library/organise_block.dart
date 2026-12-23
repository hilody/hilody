import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/browse/list_prefs_providers.dart';
import '../../../../library/state/scan/album_grouping_settings.dart';
import '../../../../library/state/membership/membership_providers.dart';
import '../../../../library/state/scan/read_rules_settings.dart';
import '../../../../library/state/song_lookup/song_lookup_providers.dart';
import '../../settings_routes.dart';
import 'language_source_row.dart';
import 'number_style_row.dart';

/// Block "Organise": how the library is arranged.
class OrganiseBlock extends ConsumerWidget {
  const OrganiseBlock({super.key});

  String _albumGroupingValue(
    AppLocalizations l10n, {
    required bool byArtist,
    required bool byYear,
  }) => switch ((byArtist, byYear)) {
    (true, true) => l10n.settingsAlbumGroupingValueArtistYear,
    (true, false) => l10n.settingsAlbumGroupingValueArtist,
    (false, true) => l10n.settingsAlbumGroupingValueYear,
    (false, false) => l10n.settingsAlbumGroupingValueTitleOnly,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final compact = ref.watch(compactFoldersProvider);
    final artistSeparators = ref.watch(artistSeparatorsProvider);
    final genreSeparators = ref.watch(genreSeparatorsProvider);
    final byArtist = ref.watch(albumByAlbumArtistProvider);
    final byYear = ref.watch(albumByYearProvider);
    return SetupSection(
      title: Text(l10n.settingsLibraryBlockOrganise),
      children: [
        SetupValueRow(
          icon: KIcons.artistsMany,
          title: Text(l10n.settingsLibraryArtistSplit),
          value: Text(
            l10n.settingsLibrarySeparatorCount(artistSeparators.length),
          ),
          onTap: () => context.push(SettingsPaths.artistSplit),
        ),
        SetupValueRow(
          icon: KIcons.genres,
          title: Text(l10n.settingsLibraryGenreSplit),
          value: Text(
            l10n.settingsLibrarySeparatorCount(genreSeparators.length),
          ),
          onTap: () => context.push(SettingsPaths.genreSplit),
        ),
        const LanguageSourceRow(),
        const NumberStyleRow(),
        SetupValueRow(
          icon: KIcons.albums,
          title: Text(l10n.settingsLibraryAlbumGrouping),
          value: Text(
            _albumGroupingValue(l10n, byArtist: byArtist, byYear: byYear),
          ),
          onTap: () => context.push(SettingsPaths.albumGrouping),
        ),
        KSwitchRow(
          leading: const Icon(KIcons.folders),
          title: Text(l10n.settingsLibraryMergeFolders),
          subtitle: Text(l10n.settingsLibraryMergeFoldersDesc),
          switchLabel: l10n.settingsLibraryMergeFolders,
          value: compact,
          onChanged: (v) => ref.read(compactFoldersProvider.notifier).set(v),
        ),
        if (ref.watch(songLookupPluginProvider) != null)
          KSwitchRow(
            leading: const Icon(KIcons.search),
            title: Text(l10n.settingsSongLookup),
            subtitle: Text(l10n.settingsSongLookupHint),
            switchLabel: l10n.settingsSongLookup,
            value: ref.watch(songLookupEnabledProvider),
            onChanged: ref.read(songLookupEnabledProvider.notifier).set,
          ),
      ],
    );
  }
}

/// Block "Removed": the local tracks the user excluded from the library.
class RemovedBlock extends ConsumerWidget {
  const RemovedBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final count = ref.watch(excludedCountProvider).value ?? 0;
    return SetupSection(
      title: Text(l10n.settingsLibraryBlockRemoved),
      children: [
        SetupValueRow(
          icon: KIcons.hideFromLibrary,
          title: Text(l10n.settingsLibraryRemoved),
          value: Text(
            count > 0
                ? l10n.librarySongCount(count)
                : l10n.settingsLibraryRemovedNone,
          ),
          onTap: () => context.push(SettingsPaths.removed),
        ),
      ],
    );
  }
}
