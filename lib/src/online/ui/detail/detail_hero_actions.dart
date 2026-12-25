import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/play_shuffle_buttons.dart';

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
    this.trailing = const [],
  });

  final bool artist;
  final bool canPlay;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;

  /// Buttons after shuffle (radio, add to, copy link).
  final List<Widget> trailing;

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
    trailing: trailing,
  );
}

/// The buttons after shuffle in the hero row: radio (only when [onRadio] is
/// given: the plugin has `related` and a track is loaded), add to, and copy
/// link (only when [onCopyLink] is given: the page has a link that may be
/// copied). [onAddTo] null disables its button.
List<Widget> detailHeroTrailing(
  BuildContext context, {
  VoidCallback? onRadio,
  required VoidCallback? onAddTo,
  VoidCallback? onCopyLink,
}) {
  final l10n = AppLocalizations.of(context);
  // Light buttons (no 48 dp box): five of them fit the hero's column.
  Widget button(String tooltip, IconData icon, VoidCallback? onPressed) =>
      KIconButton(tooltip: tooltip, icon: icon, onPressed: onPressed);
  return [
    if (onRadio != null)
      button(l10n.onlineKindRadio, KIcons.startRadio, onRadio),
    button(l10n.onlineAddTo, KIcons.playlistAdd, onAddTo),
    if (onCopyLink != null)
      button(l10n.onlineCopyLink, KIcons.installLink, onCopyLink),
  ];
}
