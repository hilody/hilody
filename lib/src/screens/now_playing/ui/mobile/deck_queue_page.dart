import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/format/duration_clock.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/state/up_next_provider.dart';
import '../../../../playback/ui/track_cover.dart';

const deckNextPage = 'next';

/// Text of a song row and its lines: the title over the artist.
const double _titleSize = 15;
const double _artistSize = 13;
const double _titleLine = 20;
const double _artistLine = 17;

/// The sentence in place of the songs.
const double _sentenceSize = 20;
const double _sentenceLine = 28;

/// What plays next: one line, or the next songs as rows.
class DeckQueuePage extends KDeckPage {
  const DeckQueuePage({
    required this.label,
    required this.spoken,
    required this.next,
    required this.cover,
    required this.onOpen,
  });

  @override
  String get id => deckNextPage;

  @override
  final String label;

  @override
  final String? spoken;

  /// The song that plays next; null where [spoken] says what happens instead.
  final TrackId? next;

  /// The cover of the next song on a one line page; null draws the queue icon.
  final Widget? cover;

  @override
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, KDeckRoom room) {
    if (room.line) {
      return KDeckLine(text: spoken, leading: cover);
    }
    final height = room.size.height - room.foot;
    if (next case final id?) {
      return _Songs(next: id, height: height, moves: room.moves);
    }
    return _Sentence(spoken ?? '', height: height);
  }
}

/// The end of the queue, or a reshuffle, in words.
class _Sentence extends StatelessWidget {
  const _Sentence(this.text, {required this.height});

  final String text;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final line =
        MediaQuery.textScalerOf(context).scale(_sentenceSize) *
        _sentenceLine /
        _sentenceSize;
    final two = KSpace.x1 + 2 * line <= height;
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(KSpace.x6, KSpace.x1, KSpace.x6, 0),
        child: Text(
          text,
          maxLines: two ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge!.copyWith(
            fontSize: _sentenceSize,
            height: _sentenceLine / _sentenceSize,
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// The next songs in [height]: as many whole rows as fit, or two that share
/// it where two of the usual height do not. Under whole rows of the usual height one more runs
/// on under the system bar, faded from the end of the last whole one.
class _Songs extends ConsumerWidget {
  const _Songs({required this.next, required this.height, required this.moves});

  final TrackId next;
  final double height;
  final Listenable moves;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scaler = MediaQuery.textScalerOf(context);
    final big = scaler.scale(10) >= 16;
    // Whole dp; a sum of scaled heights may land a hair off.
    final twoLines =
        (scaler.scale(_titleSize) * _titleLine / _titleSize +
                scaler.scale(_artistSize) * _artistLine / _artistSize -
                1e-6)
            .ceilToDouble();
    final usual = math.max(46.0, twoLines + 2);
    var rows = math.max(1, height ~/ usual);
    var row = math.min(usual, height);
    final half = (height / 2).floorToDouble();
    final shared = rows < 2 && half >= twoLines;
    if (shared) {
      rows = 2;
      row = half;
    }
    final drawn = shared || big ? rows : rows + 1;
    final ids = [
      next,
      ...ref.watch(upcomingProvider(drawn)).ids.skip(1).take(drawn - 1),
    ];
    final songs = OverflowBox(
      alignment: Alignment.topCenter,
      maxHeight: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, id) in ids.take(drawn).indexed)
            _SongRow(
              id,
              key: ValueKey(i),
              height: row,
              artist: row >= twoLines,
              duration: !big,
            ),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        songs,
        if (drawn > rows)
          Positioned.fill(
            top: rows * row,
            child: KGroundFade(moves: moves),
          ),
      ],
    );
  }
}

/// One song; it watches that song alone.
class _SongRow extends ConsumerWidget {
  const _SongRow(
    this.id, {
    super.key,
    required this.height,
    required this.artist,
    required this.duration,
  });

  final TrackId id;
  final double height;

  /// Whether there is room for the artist under the title.
  final bool artist;
  final bool duration;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (pending, title, by, length, art) = ref.watch(
      trackInfoProvider(id).select(
        (a) => (
          !a.hasValue && !a.hasError,
          a.value?.title,
          a.value?.artist,
          a.value?.durationMs,
          TrackArt.ofOrNone(a.value),
        ),
      ),
    );
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final titleStyle = theme.textTheme.titleSmall!.copyWith(
      fontSize: _titleSize,
      height: _titleLine / _titleSize,
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurface,
    );
    final small = theme.textTheme.bodySmall!.copyWith(
      fontSize: _artistSize,
      height: _artistLine / _artistSize,
      color: muted,
    );
    final side = math.min(height - KSpace.x2, 60.0);
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: KSpace.x6),
        child: Row(
          children: [
            TrackCover(
              art: art,
              size: CoverSize.thumb,
              dimension: side,
              decodeSize: side,
              radius: KRadius.xs,
            ),
            const SizedBox(width: KSpace.x3),
            Expanded(
              child: pending
                  ? KSkeletonLine(
                      fontSize: titleStyle.fontSize!,
                      lineHeight: titleStyle.height!,
                      widthFactor: 0.6,
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          title ??
                              AppLocalizations.of(context).libraryInfoUnknown,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                        if (artist && by != null && by.isNotEmpty)
                          Text(
                            by,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: small,
                          ),
                      ],
                    ),
            ),
            if (duration && length != null) ...[
              const SizedBox(width: KSpace.x3),
              Text(formatClock(Duration(milliseconds: length)), style: small),
            ],
          ],
        ),
      ),
    );
  }
}
