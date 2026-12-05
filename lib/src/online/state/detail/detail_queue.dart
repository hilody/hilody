import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import 'detail_key.dart';
import 'detail_state.dart';

/// The cards a tap on a row of the loaded `tracks` plays around: every
/// loaded track row, in screen order.
List<OnlineCard> detailRowQueue(DetailLoaded state) => [
  for (final c in state.rows)
    if (c.kind == OnlineCardKind.track) c,
];

/// The cards of the hero play and shuffle buttons.
///
/// Album: the loaded `tracks` rows only. Artist: the `tracks` rows, then the
/// track cards of the `list` and `top` sections in screen order (shelves
/// hold other kinds of things and are not played). A repeated id counts
/// once, the first wins.
List<OnlineCard> detailPlayAll(DetailKey key, DetailLoaded state) => [
  ...detailRowQueue(state),
  ...detailSectionTracks(key, state),
];

/// The track cards after the `tracks` rows in [detailPlayAll]: an artist's
/// `list` and `top` sections in screen order (not those already in the
/// loaded rows); empty for an album.
List<OnlineCard> detailSectionTracks(DetailKey key, DetailLoaded state) {
  if (key.kind != OnlineCardKind.artist) return const [];
  final seen = {for (final c in detailRowQueue(state)) c.id};
  return [
    for (final s in state.sections)
      if (s.layout != SectionLayout.shelf)
        for (final c in s.cards)
          if (c.kind == OnlineCardKind.track && seen.add(c.id)) c,
  ];
}
