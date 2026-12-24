import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../media/domain/track_info.dart';
import '../../../../playback/domain/queue_neighbours.dart';
import '../../../../playback/state/queue_view_provider.dart';
import '../../../../playback/state/track_info_providers.dart';
import 'cover_swipe.dart';

/// Where Previous and Next go; equal while the two stay the same entries.
final _neighboursProvider = Provider.autoDispose((ref) {
  final view = ref.watch(queueViewProvider).value;
  final n = view == null
      ? QueueNeighbours.none
      : neighboursOf(view.items, view.current, view.repeat);
  return (previous: n.previous, next: n.next);
});

/// One neighbour of the current song; its [info] is null while it is not read,
/// or not known yet.
typedef SwipeNeighbour = ({TrackInfo? info});

/// Gives [builder] the two songs a swipe can bring in (null: nowhere to go).
/// They stay as they were while a swipe is changing track, so the song that
/// slid in is not swapped under the eye.
class SwipeNeighbours extends ConsumerStatefulWidget {
  const SwipeNeighbours({
    super.key,
    required this.swipe,
    required this.builder,
  });

  final CoverSwipe swipe;
  final Widget Function(
    BuildContext context,
    SwipeNeighbour? previous,
    SwipeNeighbour? next,
  )
  builder;

  @override
  ConsumerState<SwipeNeighbours> createState() => _SwipeNeighboursState();
}

class _SwipeNeighboursState extends ConsumerState<SwipeNeighbours> {
  ({Neighbour previous, Neighbour next})? _shown;

  @override
  void initState() {
    super.initState();
    widget.swipe.pending.addListener(_onPending);
  }

  @override
  void dispose() {
    widget.swipe.pending.removeListener(_onPending);
    super.dispose();
  }

  void _onPending() => setState(() {});

  SwipeNeighbour? _read(Neighbour n) => switch (n) {
    NoNeighbour() => null,
    UnknownNeighbour() => (info: null),
    KnownNeighbour(:final item) => (
      info: ref.watch(trackInfoProvider(item.trackId)).value,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final fresh = ref.watch(_neighboursProvider);
    final shown = widget.swipe.pending.value ? _shown ?? fresh : fresh;
    _shown = shown;
    return widget.builder(context, _read(shown.previous), _read(shown.next));
  }
}
