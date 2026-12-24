import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/lyrics_display_prefs.dart';
import '../../../../playback/domain/now_playing_cover.dart';
import '../../settings_routes.dart';
import '../../state/display_settings.dart';
import '../lyrics/lyrics_place_preview.dart';
import '../settings_scaffold.dart';
import 'now_playing_cover_labels.dart';

/// Settings › Appearance › Now Playing cover: one preview card per kind,
/// applied at once.
class NowPlayingCoverPage extends ConsumerWidget {
  const NowPlayingCoverPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return SettingsScaffold(
      title: l10n.settingsAppearanceNowPlayingCover,
      parentPath: SettingsPaths.appearance,
      children: [
        SetupSection(
          title: Text(l10n.settingsCoverSection),
          hint: l10n.settingsCoverHint,
          hintTitle: l10n.settingsCoverSection,
          hintTooltip: l10n.settingsSectionHintTooltip(
            l10n.settingsCoverSection,
          ),
          card: false,
          children: [
            KPreviewCardGroup<NowPlayingCoverKind>(
              selected: ref.watch(nowPlayingCoverProvider),
              onChanged: (kind) =>
                  ref.read(nowPlayingCoverProvider.notifier).set(kind),
              options: [
                for (final kind in NowPlayingCoverKind.values)
                  KPreviewOption(
                    value: kind,
                    preview: LyricsPlacePreview(
                      place: LyricsNowPlayingPlace.card,
                      bleed:
                          kind == NowPlayingCoverKind.bleed ||
                          kind == NowPlayingCoverKind.arc,
                      disc: kind == NowPlayingCoverKind.disc,
                      turntable: kind == NowPlayingCoverKind.turntable,
                      arc: kind == NowPlayingCoverKind.arc,
                    ),
                    title: nowPlayingCoverName(l10n, kind),
                    caption: switch (kind) {
                      NowPlayingCoverKind.square =>
                        l10n.settingsCoverSquareDesc,
                      NowPlayingCoverKind.bleed => l10n.settingsCoverBleedDesc,
                      NowPlayingCoverKind.arc => l10n.settingsCoverArcDesc,
                      NowPlayingCoverKind.disc => l10n.settingsCoverDiscDesc,
                      NowPlayingCoverKind.turntable =>
                        l10n.settingsCoverTurntableDesc,
                    },
                    fullPicture: true,
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
