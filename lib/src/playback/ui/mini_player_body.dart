import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/cover_files.dart';
import '../../media/domain/track_art.dart';
import '../../media/domain/track_id.dart';
import '../../media/domain/track_lines.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../domain/play_failure.dart';
import '../state/track_info_providers.dart';
import 'flight_source.dart';
import 'mini_seek_band.dart';
import 'track_block.dart';
import 'track_cover.dart';

/// Cover and two text lines of the mini player, in the size of a song row.
///
/// The text scale is capped so the two lines always fit the fixed card height
/// ([maxTextScale]).
class MiniPlayerBody extends ConsumerWidget {
  const MiniPlayerBody({
    super.key,
    required this.trackId,
    required this.flight,
    required this.cardHeight,
    this.failure,
  });

  final TrackId trackId;
  final FlightSource? flight;

  /// Why the current song stopped; it takes the artist's place. Null for the
  /// neighbours.
  final PlayFailure? failure;

  /// Height of the card this body sits in.
  final double cardHeight;

  /// Corner radius of the cover: the card's radius minus the card's padding
  /// (24 - 8). Used by the current entry, the neighbours, the empty slot and
  /// the queue flight.
  static const BorderRadius coverRadius = KRadius.md;

  /// Before the cover, from the card's start edge.
  static const double coverInset = KSpace.x2;

  /// Whether a hold [at] (from the card's start edge and top) is on the cover:
  /// its width, over the card's whole height above the seek band.
  static bool holdsCover(Offset at, double cardHeight) =>
      at.dx >= coverInset &&
      at.dx <= coverInset + KMediaCard.coverSize &&
      at.dy < cardHeight - MiniSeekBand.height;

  /// Where the cover stands on a card laid at [card].
  static Rect coverRect(Rect card, TextDirection direction) => Rect.fromLTWH(
    direction == TextDirection.ltr
        ? card.left + coverInset
        : card.right - coverInset - KMediaCard.coverSize,
    card.top + (card.height - KMediaCard.coverSize) / 2,
    KMediaCard.coverSize,
    KMediaCard.coverSize,
  );

  /// Largest text scale at which a title and an artist line still fit
  /// [cardHeight] with [KSpace.x1] of room above and below.
  static double maxTextScale(double cardHeight) =>
      (cardHeight - 2 * KSpace.x1) /
      ((KMediaCardMetrics.titleSize + KMediaCardMetrics.lineSize) *
          KMediaCardMetrics.lineHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(trackInfoProvider(trackId)).value;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final why = failure == null
        ? null
        : failureBlock(
            AppLocalizations.of(context),
            failure!,
            problemLine: problemLineOf(ref, failure!, info?.remote),
          );
    final line = why?.line ?? (info == null ? '' : trackArtistLine(info));
    Widget wrap(FlightPiece piece, Widget child) => flight == null
        ? child
        : FlightPieceHost(source: flight!, piece: piece, child: child);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: coverInset),
      child: Row(
        spacing: KSpace.x3,
        children: [
          wrap(
            FlightPiece.cover,
            TrackCover(
              art: TrackArt.ofOrNone(info),
              size: CoverSize.thumb,
              dimension: KMediaCard.coverSize,
              radius: coverRadius,
            ),
          ),
          Expanded(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: maxTextScale(cardHeight),
              child: wrap(
                FlightPiece.text,
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info?.title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KMediaCardMetrics.titleStyle(text),
                    ),
                    if (line.isNotEmpty)
                      Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KMediaCardMetrics.lineStyle(text)?.copyWith(
                          color:
                              why?.colorOn(scheme) ?? scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
