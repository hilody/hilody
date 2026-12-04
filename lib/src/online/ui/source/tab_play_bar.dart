import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/browse/play_shuffle_buttons.dart';

/// The `[▶] [⤮] · N bài` bar above the rows of a flat track tab: the same
/// buttons as every track list. [count] is the number of rows loaded;
/// [more] (a `next` page exists) shows "N+ bài" (N grows as pages load); once
/// the list has ended the exact count shows ("N bài"). The buttons are off
/// while there is nothing to play.
class TabPlayBar extends StatelessWidget {
  const TabPlayBar({
    super.key,
    required this.count,
    required this.more,
    required this.onPlay,
    required this.onShuffle,
  });

  final int count;
  final bool more;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final label = more
        ? l10n.onlineManySongs(count)
        : l10n.librarySongCount(count);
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
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
