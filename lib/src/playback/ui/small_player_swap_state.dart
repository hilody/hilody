import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/small_player.dart';
import '../state/small_player_providers.dart';
import 'flight_source.dart';
import 'mini_player_body.dart';

/// Where the two forms of the small player are drawn: the dock's card and the
/// cover on the floating pill.
final smallPlayerAnchorsProvider = Provider(
  (ref) => (card: GlobalKey(), pillCover: GlobalKey()),
);

/// The floating pill as a surface the player panel's flights leave from: its
/// cover and Play. The whole pill is unseen while they fly.
final pillFlightProvider = Provider((ref) {
  final flight = FlightSource();
  ref.onDispose(flight.dispose);
  return flight;
});

/// A change of style on its way: the style it goes to, the block and the cover
/// it left, and how far the pill's cover was turned then.
typedef SmallPlayerFlight = ({
  SmallPlayer to,
  Rect frame,
  Rect cover,
  double turn,
});

/// Not null while the change is being drawn; both real forms stay unseen then.
final smallPlayerSwapProvider =
    NotifierProvider<SmallPlayerSwap, SmallPlayerFlight?>(SmallPlayerSwap.new);

class SmallPlayerSwap extends Notifier<SmallPlayerFlight?> {
  @override
  SmallPlayerFlight? build() => null;

  /// Changes the style by hand. With [animate] the block and the cover fly
  /// over; a style set anywhere else simply changes.
  void start(SmallPlayer to, {required bool animate}) {
    final from = animate
        ? rectsOf(
            to == SmallPlayer.card ? SmallPlayer.bubble : SmallPlayer.card,
          )
        : null;
    state = from == null
        ? null
        : (
            to: to,
            frame: from.frame,
            cover: from.cover,
            // 0 from the card: there is no pill yet.
            turn: coverTurnAt(ref.read(smallPlayerAnchorsProvider).pillCover),
          );
    ref.read(smallPlayerProvider.notifier).set(to);
  }

  void end() => state = null;

  /// The block and the cover of [style] as laid out now, in global
  /// coordinates; null while it is not on screen.
  ({Rect frame, Rect cover})? rectsOf(SmallPlayer style) {
    final anchors = ref.read(smallPlayerAnchorsProvider);
    final card = style == SmallPlayer.card;
    final context = (card ? anchors.card : anchors.pillCover).currentContext;
    final box = context?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    if (card) {
      return (
        frame: rect,
        cover: MiniPlayerBody.coverRect(rect, Directionality.of(context!)),
      );
    }
    // ⏸ and ✕, then the skip buttons.
    final actions = 2 + ref.read(bubbleButtonsProvider).index;
    return (
      frame: Rect.fromLTWH(
        rect.left - KPillGeometry.end,
        rect.top - (KPillGeometry.height - rect.height) / 2,
        KPillGeometry.width(actions),
        KPillGeometry.height,
      ),
      cover: rect,
    );
  }
}
