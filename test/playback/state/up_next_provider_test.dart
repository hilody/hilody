import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/queue_neighbours.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/state/queue_view_provider.dart';
import 'package:hilody/src/playback/state/up_next_provider.dart';

import '../support/queue_fixtures.dart';

void main() {
  test('follows the queue view and notifies only on a new answer', () async {
    final views = StreamController<QueueView>();
    final container = ProviderContainer(
      overrides: [queueViewProvider.overrideWith((ref) => views.stream)],
    );
    addTearDown(container.dispose);
    addTearDown(views.close);
    final seen = <Neighbour>[];
    container.listen(upNextProvider, (_, next) => seen.add(next));
    final items = makeQueue(3).items;

    Future<void> send({
      int current = 0,
      int repeatTimes = 0,
      RepeatMode repeat = RepeatMode.off,
    }) async {
      views.add(
        QueueView(
          items: items,
          current: current,
          repeat: repeat,
          repeatTimes: repeatTimes,
          stopped: false,
        ),
      );
      await pumpEventQueue();
      container.read(upNextProvider);
    }

    await send();
    expect(seen, [KnownNeighbour(items[1])]);
    // Another mode, the same answer.
    await send(repeat: RepeatMode.all);
    expect(seen, hasLength(1));
    await send(repeat: RepeatMode.one);
    expect(seen.last, KnownNeighbour(items[0]));
    await send();
    await send(repeatTimes: 1);
    expect(seen.last, KnownNeighbour(items[0]));
    await send(current: 2);
    expect(seen.last, isA<NoNeighbour>());
  });
}
