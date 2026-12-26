import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../foundation/format/duration_clock.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/track_cover.dart';

const deckNextPage = 'next';

/// What plays next; a tall page lists the [more] songs after it.
class DeckQueuePage extends KDeckPage {
  const DeckQueuePage({
    required this.label,
    required this.spoken,
    required this.cover,
    required this.more,
    required this.onOpen,
  });

  @override
  String get id => deckNextPage;

  @override
  final String label;

  @override
  final String? spoken;

  /// The cover of the next song; null draws the queue icon.
  final Widget? cover;
  final List<TrackId> more;

  @override
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, KDeckRoom room) {
    final line = KDeckLine(
      label: label,
      text: spoken,
      icon: KIcons.queue,
      leading: cover,
      twoLines: !room.line,
    );
    if (room.line) return line;
    return KDeckTall(
      first: line,
      rows: [
        for (final (i, id) in more.indexed) _SongRow(id, key: ValueKey(i)),
      ],
    );
  }
}

/// One song of the tall Next page; it watches that song alone.
class _SongRow extends ConsumerWidget {
  const _SongRow(this.id, {super.key});

  final TrackId id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (title, artist, duration, art) = ref.watch(
      trackInfoProvider(id).select(
        (a) => (
          a.value?.title,
          a.value?.artist,
          a.value?.durationMs,
          TrackArt.ofOrNone(a.value),
        ),
      ),
    );
    if (title == null) return const KDeckRow(text: null);
    return KDeckRow(
      text: artist == null || artist.isEmpty ? title : '$title – $artist',
      leading: TrackCover(
        art: art,
        size: CoverSize.thumb,
        dimension: KBottomDeck.leadingSize,
        decodeSize: KBottomDeck.leadingSize,
        radius: KRadius.xs,
      ),
      trailing: duration == null
          ? null
          : formatClock(Duration(milliseconds: duration)),
    );
  }
}
