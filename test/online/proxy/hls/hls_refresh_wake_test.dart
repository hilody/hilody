import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/stream_refresh.dart';
import 'package:kanaru/src/platform/domain/network_cost.dart';

import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import '../support/scripted_network_cost.dart';
import 'support/hls_expiry_rig.dart';
import 'support/hls_rig.dart';

/// The wire from the open of a song to the reload after a 403: the network
/// event must reach the reload wait of a playthrough opened the normal way.
void main() {
  late HlsRig rig;
  late ManualOpenClock clock;
  late ScriptedCost cost;
  final logs = RigLogs();

  setUp(() async {
    logs.start();
    clock = ManualOpenClock();
    cost = ScriptedCost();
    rig = await HlsRig.start(limits: hlsManualLimits, clock: clock, cost: cost);
  });
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  test('an up in the 2 s reload wait after a 403 reloads at once', () async {
    final u = await rig.opened();
    final p = rig.w.playthroughs.lookup(rig.w.key(u))!;
    rig.serveGeneration('/b');
    rig.freshMoves(['/b']);
    // Three failed reloads; the fourth, the one the event starts, works.
    rig.up.failures['/b/media.m3u8'] = [503, 503, 503];
    final done = p.refresh!.refresh(
      RefreshCause.forbidden,
      deadline: clock.now().add(const Duration(seconds: 40)),
    );
    int hits() => rig.up.hits('/b/media.m3u8');
    Future<void> reached(int n) =>
        until(() => hits() == n, what: 'reload try $n');
    Future<void> retryLogged(int n) => until(
      () => logs.messages.any((m) => m.startsWith('hls reload retry $n ')),
      what: 'wait $n',
    );
    await reached(1);
    // The wait is armed in the turn of its log line: move the clock after.
    await retryLogged(1);
    clock.advance(const Duration(milliseconds: 500));
    await reached(2);
    await retryLogged(2);
    clock.advance(const Duration(seconds: 1));
    await reached(3);
    await retryLogged(3);
    await until(() => rig.w.wake!.listenerCount == 1, what: 'the 2 s wait');
    cost.emit(NetworkCostLevel.unmetered);
    await reached(4);
    expect(await done, isA<Refreshed>());
    expect(clock.pendingTimers, 0);
    expect(rig.w.wake!.listenerCount, 0);
  });
}
