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
List<OnlineCard> detailSectionTracks(DetailKey key, DetailLoaded state) =>
    sectionTracksAfterRows(key.kind, detailRowQueue(state), state.sections);

/// The one rule of "section tracks after the rows", shared by the page and
/// by a card's play and save: for an artist, the track cards of the
/// non-shelf [sections] (shelves hold other kinds of things) in order, minus
/// the ids of [rows]; a repeated id counts once. Empty for any other kind.
List<OnlineCard> sectionTracksAfterRows(
  OnlineCardKind kind,
  List<OnlineCard> rows,
  List<PageSection> sections,
) {
  if (kind != OnlineCardKind.artist) return const [];
  final seen = {for (final c in rows) c.id};
  return [
    for (final s in sections)
      if (s.layout != SectionLayout.shelf)
        for (final c in s.cards)
          if (c.kind == OnlineCardKind.track && seen.add(c.id)) c,
  ];
}
