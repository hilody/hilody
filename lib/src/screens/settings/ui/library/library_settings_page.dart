import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/ui/library_settings_links.dart';
import '../../../../platform/state/media_permissions_provider.dart';
import '../../../first_run/ui/exclusions_section.dart';
import '../../../first_run/ui/music_folders_section.dart';
import '../../../first_run/ui/permissions_section.dart';
import '../../../first_run/ui/setup_mode.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'cloud_settings_section.dart';
import 'library_overview_card.dart';
import 'local_copies_settings_block.dart';
import 'organise_block.dart';
import 'scan_rules_block.dart';
import 'song_sources_section.dart';

/// Settings › Library: the overview, the permissions (Android), the first-run
/// blocks for folders and exclusions, then the scan rules, the arrangement and
/// the removed tracks.
///
/// `?section=folders` scrolls to the music folders and pulses them once (also
/// when the page is already open behind another tab).
class LibrarySettingsPage extends ConsumerWidget {
  const LibrarySettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final permission = ref.watch(mediaPermissionStateProvider).value;
    return SettingsScaffold(
      title: l10n.settingsRootLibrary,
      parentPath: SettingsPaths.root,
      buildAll: true,
      revealable: true,
      children: [
        const LibraryOverviewCard(),
        if (permission != null && permission.applies)
          const PermissionsSection(mode: SetupMode.settings),
        const KRevealTarget(
          id: librarySettingsFoldersSection,
          child: MusicFoldersSection(mode: SetupMode.settings),
        ),
        const ExclusionsSection(mode: SetupMode.settings),
        const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [CloudSettingsSection(), LocalCopiesSettingsBlock()],
        ),
        const ScanRulesBlock(),
        const OrganiseBlock(),
        const SongSourcesSection(),
        const RemovedBlock(),
      ],
    );
  }
}
