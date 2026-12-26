import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/scan/album_grouping_settings.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';

final _log = Logger('settings.library');

/// Settings › Library › Album grouping: two switches that re-run album
/// grouping over stored track columns without re-reading tags from disk.
class AlbumGroupingPage extends ConsumerWidget {
  const AlbumGroupingPage({super.key});

  void _toggle(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    bool value, {
    required bool isArtist,
  }) {
    if (isArtist) {
      unawaited(ref.read(albumByAlbumArtistProvider.notifier).set(value));
    } else {
      unawaited(ref.read(albumByYearProvider.notifier).set(value));
    }
    showAppSnackBar(context, l10n.settingsAlbumGroupingUpdated);
  }

  void _regroup(BuildContext context, WidgetRef ref, AppLocalizations l10n) {
    final runner = ref.read(albumGroupingRunnerProvider);
    unawaited(
      runner.run().catchError((Object e, StackTrace st) {
        _log.warning('manual album grouping pass failed', e, st);
      }),
    );
    showAppSnackBar(context, l10n.settingsAlbumGroupingRegrouping);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final byArtist = ref.watch(albumByAlbumArtistProvider);
    final byYear = ref.watch(albumByYearProvider);
    return SettingsScaffold(
      title: l10n.settingsLibraryAlbumGrouping,
      parentPath: SettingsPaths.library,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
          child: Text(
            l10n.settingsAlbumGroupingIntro,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        SetupSection(
          title: Text(l10n.settingsAlbumGroupingSection),
          hint: l10n.settingsAlbumGroupingSectionHint,
          hintTooltip: l10n.settingsSectionHintTooltip(
            l10n.settingsAlbumGroupingSection,
          ),
          hintTitle: l10n.settingsAlbumGroupingSection,
          children: [
            KSwitchRow(
              leading: const Icon(KIcons.albumArtist),
              title: Text(l10n.settingsAlbumGroupingByArtist),
              subtitle: Text(l10n.settingsAlbumGroupingByArtistDesc),
              switchLabel: l10n.settingsAlbumGroupingByArtist,
              value: byArtist,
              onChanged: (v) => _toggle(context, ref, l10n, v, isArtist: true),
            ),
            KSwitchRow(
              leading: const Icon(KIcons.year),
              title: Text(l10n.settingsAlbumGroupingByYear),
              subtitle: Text(l10n.settingsAlbumGroupingByYearDesc),
              switchLabel: l10n.settingsAlbumGroupingByYear,
              value: byYear,
              onChanged: (v) => _toggle(context, ref, l10n, v, isArtist: false),
            ),
          ],
        ),
        SetupCard(
          children: [
            MergeSemantics(
              child: Semantics(
                button: true,
                enabled: true,
                child: SetupRowFrame(
                  leading: const Icon(KIcons.rescan),
                  title: Text(l10n.settingsAlbumGroupingRegroup),
                  subtitle: Text(l10n.settingsAlbumGroupingRegroupDesc),
                  onTap: () => _regroup(context, ref, l10n),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
