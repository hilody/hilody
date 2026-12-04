import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/state/playback_providers.dart';
import '../../domain/contract/online_card.dart';
import '../../state/search/online_play.dart';
import '../../../foundation/format/duration_clock.dart';

/// One row of a `list` section. A track plays on tap; other kinds do nothing.
/// No heart, no menu. The row that was last played from this page and is the
/// current track shows the playing look.
class OnlineSongRow extends ConsumerWidget {
  const OnlineSongRow({
    super.key,
    required this.card,
    required this.listKey,
    this.rank,
    this.onPlay,
  });

  final OnlineCard card;
  final OnlineListKey listKey;

  /// Position in a list the plugin ranked (1-based); shown on the cover.
  final int? rank;

  /// Null for a card that is not a track.
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(playedIdsProvider(listKey).select((m) => m[card.id]));
    final playing = id != null && ref.watch(isCurrentTrackProvider(id));
    final duration = card.duration;
    final round = card.kind == OnlineCardKind.artist;
    return KMediaCard(
      title: card.title,
      line2: card.artist ?? card.subtitle,
      leading: _cover(round),
      circleLeading: round,
      top: duration == null ? null : Text(formatClock(duration)),
      current: playing,
      currentLabel: AppLocalizations.of(context).libraryNowPlaying,
      onTap: onPlay,
    );
  }

  Widget _cover(bool round) {
    final cover = KCover(
      image: null,
      size: KMediaCard.coverSize,
      placeholderSeed: card.id,
      circle: round,
      radius: KMediaCard.coverRadius,
    );
    final rank = this.rank;
    if (rank == null) return cover;
    return Stack(
      children: [
        cover,
        PositionedDirectional(
          bottom: KSpace.x1,
          end: KSpace.x1,
          child: KCoverNumberBadge(number: rank, top: rank <= 3),
        ),
      ],
    );
  }
}
