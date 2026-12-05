import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/play_shuffle_buttons.dart';

/// The hero's button row of an album or artist page: ▶ and ⤮ (an artist has
/// ⤮ only, filled) on one line at every width, off while no track is loaded.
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
    shuffleOnly: artist,
    playLabel: AppLocalizations.of(context).libraryPlay,
    onPlay: canPlay ? onPlay : null,
    onShuffle: canPlay ? onShuffle : null,
    trailing: trailing,
  );
}
