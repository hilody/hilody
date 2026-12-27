import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/lyrics_display_prefs.dart';
import '../../../../lyrics/state/lyrics_settings.dart';
import '../../../../lyrics/ui/lyrics_place_names.dart';
import '../../../../playback/domain/now_playing_cover.dart';
import '../../settings_routes.dart';
import '../../state/display_settings.dart';
import '../lyrics/lyrics_place_preview.dart';
import '../settings_scaffold.dart';
import 'now_playing_cover_labels.dart';

/// Settings › Appearance › Now Playing (the phone's): the cover kind and where
/// the lyrics go, one row of cards each, applied at once. Also opened from the
/// Now Playing ⋮ menu, over the player, at the lyrics row ([atLyrics]).
class NowPlayingSettingsPage extends ConsumerStatefulWidget {
  const NowPlayingSettingsPage({super.key, this.atLyrics = false});

  final bool atLyrics;

  @override
  ConsumerState<NowPlayingSettingsPage> createState() =>
      _NowPlayingSettingsPageState();
}

class _NowPlayingSettingsPageState
    extends ConsumerState<NowPlayingSettingsPage> {
  final _lyrics = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.atLyrics) _showLyrics();
  }

  @override
  void didUpdateWidget(NowPlayingSettingsPage old) {
    super.didUpdateWidget(old);
    if (widget.atLyrics && !old.atLyrics) _showLyrics();
  }

  void _showLyrics() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final target = _lyrics.currentContext;
    if (target != null) Scrollable.ensureVisible(target);
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final place = ref.watch(lyricsNowPlayingPlaceProvider);
    String position(String name, int index, int count) =>
        l10n.settingsStripPosition(name, index, count);
    Widget row<T>({
      Key? key,
      required String title,
      required String hint,
      required T selected,
      required ValueChanged<T> onChanged,
      required List<KPreviewOption<T>> options,
    }) => SetupSection(
      key: key,
      card: false,
      title: Text(title),
      hint: hint,
      hintTitle: title,
      hintTooltip: l10n.settingsSectionHintTooltip(title),
      children: [
        KPreviewStrip<T>(
          tall: true,
          label: title,
          positionLabel: position,
          scrollBackLabel: l10n.settingsStripBack,
          scrollForwardLabel: l10n.settingsStripForward,
          selected: selected,
          onChanged: onChanged,
          options: options,
        ),
      ],
    );
    return SettingsScaffold(
      title: l10n.settingsNowPlaying,
      parentPath: SettingsPaths.appearance,
      buildAll: true,
      children: [
        row<NowPlayingCoverKind>(
          title: l10n.settingsNowPlayingCover,
          hint: l10n.settingsCoverHint,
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
                  NowPlayingCoverKind.square => l10n.settingsCoverSquareDesc,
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
        Column(
          key: _lyrics,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row<LyricsNowPlayingPlace>(
              title: l10n.settingsNowPlayingLyrics,
              hint: l10n.lyricsPlaceHint,
              selected: place,
              onChanged: (next) =>
                  ref.read(lyricsNowPlayingPlaceProvider.notifier).set(next),
              options: [
                for (final option in LyricsNowPlayingPlace.values)
                  KPreviewOption(
                    value: option,
                    preview: LyricsPlacePreview(place: option),
                    title: lyricsPlaceName(l10n, option),
                    caption: switch (option) {
                      LyricsNowPlayingPlace.card => l10n.lyricsPlaceCardDesc,
                      LyricsNowPlayingPlace.cover => l10n.lyricsPlaceCoverDesc,
                      LyricsNowPlayingPlace.under => l10n.lyricsPlaceUnderDesc,
                      LyricsNowPlayingPlace.title => l10n.lyricsPlaceTitleDesc,
                    },
                    fullPicture: true,
                  ),
              ],
            ),
            if (place != LyricsNowPlayingPlace.card)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  KSpace.x1,
                  KSpace.x2,
                  KSpace.x1,
                  0,
                ),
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
