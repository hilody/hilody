import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/lyrics_display_prefs.dart';
import '../../../../lyrics/state/lyrics_settings.dart';
import '../../../../lyrics/ui/lyrics_place_names.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'lyrics_place_preview.dart';

/// Settings › Lyrics › Lyrics in Now Playing: one preview card per place,
/// applied at once. Also opened from the Now Playing ⋮ menu, over the player.
class LyricsNowPlayingPage extends ConsumerWidget {
  const LyricsNowPlayingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    String line(LyricsNowPlayingPlace place) => switch (place) {
      LyricsNowPlayingPlace.card => l10n.lyricsPlaceCardDesc,
      LyricsNowPlayingPlace.cover => l10n.lyricsPlaceCoverDesc,
      LyricsNowPlayingPlace.under => l10n.lyricsPlaceUnderDesc,
      LyricsNowPlayingPlace.title => l10n.lyricsPlaceTitleDesc,
    };
    return SettingsScaffold(
      title: l10n.lyricsPlaceSetting,
      parentPath: SettingsPaths.lyrics,
      children: [
        SetupSection(
          title: Text(l10n.lyricsPlaceSection),
          hint: l10n.lyricsPlaceHint,
          hintTitle: l10n.lyricsPlaceSection,
          hintTooltip: l10n.settingsSectionHintTooltip(l10n.lyricsPlaceSection),
          card: false,
          children: [
            KPreviewCardGroup<LyricsNowPlayingPlace>(
              selected: ref.watch(lyricsNowPlayingPlaceProvider),
              onChanged: (place) =>
                  ref.read(lyricsNowPlayingPlaceProvider.notifier).set(place),
              options: [
                for (final place in LyricsNowPlayingPlace.values)
                  KPreviewOption(
                    value: place,
                    preview: LyricsPlacePreview(place: place),
                    title: lyricsPlaceName(l10n, place),
                    caption: line(place),
                    fullPicture: true,
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: KSpace.x3),
              child: Text(
                l10n.lyricsPlaceSmallScreens,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
