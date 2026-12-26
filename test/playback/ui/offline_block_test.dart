import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';

import '../../online/proxy/support/scripted_network_cost.dart';

void main() {
  test('offline only when the system says so, and as it changes', () {
    final cost = ScriptedCost(sync: true);
    final container = ProviderContainer(
      overrides: [networkCostProvider.overrideWithValue(cost)],
    );
    addTearDown(container.dispose);
    final seen = <bool>[];
    container.listen(
      networkOfflineProvider,
      (_, next) => seen.add(next),
      fireImmediately: true,
    );
    for (final level in [
      NetworkCostLevel.unknown,
      NetworkCostLevel.offline,
      NetworkCostLevel.metered,
    ]) {
      cost.current = level;
      cost.emit(level);
      container.read(networkOfflineProvider);
    }
    expect(seen, [false, true, false]);
  });
}
