import 'search_hit.dart';

/// What one place has for a list; [pending] while it is still being asked.
typedef PlaceHits = ({List<SearchHit> hits, bool pending});

/// Grey rows held for a place that has not answered, unless the list says
/// otherwise.
const skeletonsPerPlace = 2;

/// The rows of one list, a null row being a grey one.
///
/// [shown] are the keys already locked: they come first, in that order, and
/// never move (one whose result is gone for now leaves no row but keeps its
/// place). What is not among them is interleaved, one result of each place in
/// the order of [places]. The list locks when no place is pending or the wait
/// is over ([expired]); until then a place with nothing to add holds grey rows
/// at its own turns, [skeletons] of them. The returned `order` is the keys
/// locked from now on.
({List<SearchHit?> rows, List<HitKey> order, bool locked}) orderHits(
  List<PlaceHits> places, {
  List<HitKey> shown = const [],
  bool expired = false,
  int skeletons = skeletonsPerPlace,
}) {
  final locked = expired || !places.any((p) => p.pending);
  final byKey = {
    for (final p in places)
      for (final h in p.hits) h.key: h,
  };
  final taken = shown.toSet();
  final columns = <List<SearchHit?>>[];
  var height = 0;
  for (final p in places) {
    List<SearchHit?> column = [
      for (final h in p.hits)
        if (!taken.contains(h.key)) h,
    ];
    if (column.isEmpty && p.pending && !locked) {
      column = List.filled(skeletons, null);
    }
    columns.add(column);
    if (column.length > height) height = column.length;
  }
  final tail = [
    for (var i = 0; i < height; i++)
      for (final column in columns)
        if (i < column.length) column[i],
  ];
  return (
    rows: [for (final key in shown) ?byKey[key], ...tail],
    order: locked ? [for (final k in shown) if (byKey.containsKey(k)) k, for (final h in tail) ?h?.key] : shown,
    locked: locked,
  );
}
