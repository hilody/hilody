import 'queue_logic.dart';

/// What lies on one side of the current entry, for a surface that shows it
/// before the user commits to it.
sealed class Neighbour {
  const Neighbour();
}

/// Nothing to go to: the command only restarts the entry or reports the end.
class NoNeighbour extends Neighbour {
  const NoNeighbour();
}

/// The entry a Next or Previous goes to.
class KnownNeighbour extends Neighbour {
  const KnownNeighbour(this.item);

  final QueueItem item;

  @override
  bool operator ==(Object other) =>
      other is KnownNeighbour && other.item == item;

  @override
  int get hashCode => item.hashCode;
}

/// There is somewhere to go, but not yet which entry: the last entry of a
/// reshuffled pass goes to the first of a new random order.
class UnknownNeighbour extends Neighbour {
  const UnknownNeighbour();
}

/// The entries a manual Previous and Next lead to.
class QueueNeighbours {
  const QueueNeighbours({required this.previous, required this.next});

  static const none = QueueNeighbours(
    previous: NoNeighbour(),
    next: NoNeighbour(),
  );

  final Neighbour previous;
  final Neighbour next;
}

/// Where Previous and Next from [current] go, from the same rules the
/// controller uses ([previousIndex], [nextIndex] with `auto: false`), so what
/// a surface shows is what the command does. Fewer than two entries, or
/// nothing current: no neighbours (the commands still run: they restart the
/// entry or report the end).
QueueNeighbours neighboursOf(
  List<QueueItem> items,
  int? current,
  RepeatMode repeat,
) {
  if (current == null || current < 0 || current >= items.length) {
    return QueueNeighbours.none;
  }
  if (items.length < 2) return QueueNeighbours.none;
  final s = QueueState(items: items, current: current, repeat: repeat);
  Neighbour at(int? i) => i == null || i == current
      ? const NoNeighbour()
      : KnownNeighbour(items[i]);
  final endsPass =
      repeat == RepeatMode.allShuffled && current == items.length - 1;
  return QueueNeighbours(
    previous: at(previousIndex(s)),
    next: endsPass ? const UnknownNeighbour() : at(nextIndex(s, auto: false)),
  );
}

/// What plays when the current entry ends by itself, under the rules of
/// [nextIndex] with `auto: true`. It differs from the manual Next of
/// [neighboursOf] under repeat one and a counted repeat ([repeatTimes] extra
/// plays still to come), where the entry plays again, and in a one-entry queue
/// that wraps.
Neighbour upNextOf(
  List<QueueItem> items,
  int? current,
  RepeatMode repeat, {
  int repeatTimes = 0,
}) {
  if (current == null || current < 0 || current >= items.length) {
    return const NoNeighbour();
  }
  if (repeat == RepeatMode.one || repeatTimes > 0) {
    return KnownNeighbour(items[current]);
  }
  // [neighboursOf] has nowhere to *go* in a one-entry queue, but it goes on.
  if (items.length == 1) {
    return switch (repeat) {
      // Nothing to reshuffle either.
      RepeatMode.all ||
      RepeatMode.allShuffled => KnownNeighbour(items[current]),
      RepeatMode.off || RepeatMode.one => const NoNeighbour(),
    };
  }
  return neighboursOf(items, current, repeat).next;
}

/// The entries that play after the current one by itself, in order and at most
/// [limit], under the rules of [upNextOf]: a counted repeat plays the current
/// one again first, repeat all wraps for one round, repeat one shows its one
/// entry once, and a reshuffled pass ends the list at its last entry.
List<QueueItem> upcomingOf(
  List<QueueItem> items,
  int? current,
  RepeatMode repeat, {
  int repeatTimes = 0,
  required int limit,
}) {
  if (current == null || current < 0 || current >= items.length || limit <= 0) {
    return const [];
  }
  if (repeat == RepeatMode.one) return [items[current]];
  final wraps =
      repeat == RepeatMode.all ||
      (repeat == RepeatMode.allShuffled && items.length == 1);
  final out = [
    for (var i = 0; i < repeatTimes && i < limit; i++) items[current],
  ];
  var at = current;
  while (out.length < limit) {
    var next = at + 1;
    if (next >= items.length) {
      if (!wraps) break;
      next = 0;
    }
    out.add(items[next]);
    if (next == current) break;
    at = next;
  }
  return out;
}
