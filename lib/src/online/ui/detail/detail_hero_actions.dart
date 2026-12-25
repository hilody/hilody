import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/play_shuffle_buttons.dart';
import '../../../library/ui/menus/more_button.dart';

/// The hero's button row of an album, playlist or artist page: ▶ and ⤮ (an
/// artist has ⤮ only, filled with its word) on one line at every width, off
/// while no track is loaded.
class DetailHeroActions extends StatelessWidget {
  const DetailHeroActions({
    super.key,
    required this.artist,
    required this.canPlay,
    required this.onPlay,
    required this.onShuffle,
    this.onMenu,
  });

  final bool artist;
  final bool canPlay;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;

  /// Opens the page's ⋮; null hides it (the page has nothing for it).
  final void Function(BuildContext context, {required bool viaKeyboard})?
  onMenu;

  @override
  Widget build(BuildContext context) => PlayShuffleButtons(
    compact: false,
    oneLine: true,
    labelled: true,
    shuffleOnly: artist,
    shuffleLabel: AppLocalizations.of(context).onlineArtistShuffle,
    playLabel: AppLocalizations.of(context).libraryPlay,
    onPlay: canPlay ? onPlay : null,
    onShuffle: canPlay ? onShuffle : null,
    trailing: [
      if (onMenu case final open?)
        Builder(
          builder: (context) => LibraryMoreButton(
            large: true,
            onPressed: ({required viaKeyboard}) =>
                open(context, viaKeyboard: viaKeyboard),
          ),
        ),
    ],
  );
}
