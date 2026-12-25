import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'library_list_scaffold.dart';
import 'play_shuffle_buttons.dart';

/// `[▶] [⤮] · label`: the bar of a flat song list without sort and filter.
/// [label] is the song count; the buttons are off while their callback is null.
class PlayCountBar extends StatelessWidget {
  const PlayCountBar({
    super.key,
    required this.label,
    required this.onPlay,
    required this.onShuffle,
  });

  final String label;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      // ▶ sits 8 from the cover edge, like the bar of the songs list.
      padding: EdgeInsets.symmetric(horizontal: libraryBarGutter(context)),
      child: SizedBox(
        height: KListSortFilterBar.height,
        child: Row(
          children: [
            PlayShuffleButtons(
              playLabel: l10n.libraryPlayAll,
              onPlay: onPlay,
              onShuffle: onShuffle,
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(left: KSpace.x3),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
