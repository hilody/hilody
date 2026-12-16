import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/network_wake.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';

import '../../online/proxy/support/scripted_network_cost.dart';

void main() {
  late ScriptedCost cost;
  late NetworkWake wake;

  setUp(() {
    cost = ScriptedCost(sync: true);
    wake = NetworkWake(cost);
  });
  tearDown(() => wake.close());

  test('only metered and unmetered are an up', () {
    var calls = 0;
    wake.listen(() => calls++);
    cost.emit(NetworkCostLevel.offline);
    cost.emit(NetworkCostLevel.unknown);
    expect((wake.ups, calls), (0, 0));
    cost.emit(NetworkCostLevel.unmetered);
    cost.emit(NetworkCostLevel.metered);
    expect((wake.ups, calls), (2, 2));
  });

  test('a stream error and the end of the stream wake nobody', () async {
    var calls = 0;
    wake.listen(() => calls++);
    cost.emitError();
    await cost.end();
    expect((wake.ups, calls), (0, 0));
  });

  test('a listener removed by the returned function hears nothing', () {
    var calls = 0;
    final remove = wake.listen(() => calls++);
    remove();
    cost.emit(NetworkCostLevel.unmetered);
    expect((calls, wake.listenerCount), (0, 0));
  });

  test('a listener may remove itself or another while it is called', () {
    final heard = <String>[];
    late void Function() removeB;
    late void Function() removeA;
    removeA = wake.listen(() {
      heard.add('a');
      removeA();
      removeB();
    });
    removeB = wake.listen(() => heard.add('b'));
    cost.emit(NetworkCostLevel.unmetered);
    // b was removed before its turn: it is not called.
    expect(heard, ['a']);
    expect(wake.listenerCount, 0);
  });

  test('close cancels the one subscription and drops the listeners', () {
    wake.listen(() {});
    expect(cost.hasListener, isTrue);
    wake.close();
    expect(cost.hasListener, isFalse);
    expect(wake.listenerCount, 0);
    var calls = 0;
    wake.listen(() => calls++)();
    cost.emit(NetworkCostLevel.unmetered);
    expect((wake.ups, calls), (0, 0), reason: 'an event after close');
    expect(cost.disposeCalls, 0, reason: 'the source belongs to its owner');
  });
}
