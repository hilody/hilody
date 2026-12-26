import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/network_cost/network_cost_channel.dart';
import 'package:hilody/src/platform/data/network_cost/network_cost_holder.dart';
import 'package:hilody/src/platform/data/network_cost/network_cost_linux.dart';
import 'package:hilody/src/platform/data/network_cost/network_cost_unsupported.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';

class _Holder extends NetworkCostHolder {
  _Holder() : super();
  var stopped = 0;

  @override
  Future<void> stopWatching() async => stopped++;
}

class _FakeManager implements NetworkManagerSource {
  (int?, int?) values = (null, null);
  Object? failure;
  final _changed = StreamController<void>.broadcast();
  var closed = 0;

  @override
  Future<(int?, int?)> read() async {
    if (failure != null) throw failure!;
    return values;
  }

  @override
  Stream<void> get changed => _changed.stream;

  void announce() => _changed.add(null);

  @override
  Future<void> close() async {
    closed++;
    await _changed.close();
  }
}

/// Lets queued microtasks and zero-delay events run.
Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('networkCostFromNetworkManager', () {
    test('metered yes and guess-yes are metered', () {
      expect(
        networkCostFromNetworkManager(metered: 1, state: 70),
        NetworkCostLevel.metered,
      );
      expect(
        networkCostFromNetworkManager(metered: 3, state: 70),
        NetworkCostLevel.metered,
      );
    });

    test('metered no, guess-no and unknown are unmetered', () {
      for (final metered in [0, 2, 4, 99]) {
        expect(
          networkCostFromNetworkManager(metered: metered, state: 70),
          NetworkCostLevel.unmetered,
          reason: 'metered $metered',
        );
      }
    });

    test('asleep and disconnected are offline, even when marked metered', () {
      expect(
        networkCostFromNetworkManager(metered: 1, state: 10),
        NetworkCostLevel.offline,
      );
      expect(
        networkCostFromNetworkManager(metered: 2, state: 20),
        NetworkCostLevel.offline,
      );
    });

    test('disconnecting and connecting carry nothing yet: offline', () {
      for (final state in [30, 40]) {
        expect(
          networkCostFromNetworkManager(metered: 2, state: state),
          NetworkCostLevel.offline,
          reason: 'state $state',
        );
      }
    });

    test('a local-only link and an unknown state are not offline', () {
      for (final state in [0, 50, 60, 70]) {
        expect(
          networkCostFromNetworkManager(metered: 2, state: state),
          NetworkCostLevel.unmetered,
          reason: 'state $state',
        );
      }
    });

    test('values that could not be read give unmetered', () {
      expect(networkCostFromNetworkManager(), NetworkCostLevel.unmetered);
    });
  });

  group('NetworkCostHolder', () {
    test('tells listeners only about real changes', () async {
      final holder = _Holder();
      final seen = <NetworkCostLevel>[];
      holder.changes.listen(seen.add);
      expect(holder.current, NetworkCostLevel.unknown);

      holder.update(NetworkCostLevel.unknown);
      holder.update(NetworkCostLevel.metered);
      holder.update(NetworkCostLevel.metered);
      holder.update(NetworkCostLevel.unmetered);
      await settle();

      expect(seen, [NetworkCostLevel.metered, NetworkCostLevel.unmetered]);
      expect(holder.current, NetworkCostLevel.unmetered);
    });

    test(
      'dispose stops watching once, ends the stream, ignores updates',
      () async {
        final holder = _Holder();
        final done = holder.changes.toList();
        await holder.dispose();
        await holder.dispose();
        holder.update(NetworkCostLevel.metered);
        expect(holder.stopped, 1);
        expect(await done, isEmpty);
        expect(holder.current, NetworkCostLevel.unknown);
      },
    );
  });

  group('LinuxNetworkCost', () {
    test('reads at start and follows property changes', () async {
      final manager = _FakeManager()..values = (1, 70);
      final cost = LinuxNetworkCost(source: manager);
      addTearDown(cost.dispose);
      expect(cost.current, NetworkCostLevel.unmetered);
      final seen = <NetworkCostLevel>[];
      cost.changes.listen(seen.add);

      await settle();
      expect(cost.current, NetworkCostLevel.metered);

      manager.values = (2, 70);
      manager.announce();
      await settle();
      manager.values = (2, 20);
      manager.announce();
      await settle();

      expect(seen, [
        NetworkCostLevel.metered,
        NetworkCostLevel.unmetered,
        NetworkCostLevel.offline,
      ]);
    });

    test('a read that fails reads as unmetered', () async {
      final manager = _FakeManager()..values = (1, 70);
      final cost = LinuxNetworkCost(source: manager);
      addTearDown(cost.dispose);
      await settle();
      expect(cost.current, NetworkCostLevel.metered);

      manager
        ..failure = StateError('bus gone')
        ..announce();
      await settle();
      expect(cost.current, NetworkCostLevel.unmetered);
    });

    test('values NetworkManager does not give read as unmetered', () async {
      final manager = _FakeManager();
      final cost = LinuxNetworkCost(source: manager);
      addTearDown(cost.dispose);
      await settle();
      expect(cost.current, NetworkCostLevel.unmetered);
    });

    test('dispose closes the client and ignores a late read', () async {
      final manager = _FakeManager()..values = (1, 70);
      final cost = LinuxNetworkCost(source: manager);
      await cost.dispose();
      await settle();
      expect(manager.closed, 1);
      expect(cost.current, NetworkCostLevel.unmetered);
    });
  });

  group('ChannelNetworkCost', () {
    const channel = EventChannel('test/network_cost');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    MockStreamHandlerEventSink? sink;
    var cancels = 0;

    setUp(() {
      sink = null;
      cancels = 0;
      messenger.setMockStreamHandler(
        channel,
        MockStreamHandler.inline(
          onListen: (arguments, events) {
            sink = events;
            events.success('metered');
          },
          onCancel: (arguments) => cancels++,
        ),
      );
    });

    tearDown(() => messenger.setMockStreamHandler(channel, null));

    test('maps the names the native side sends', () {
      expect(networkCostLevelOfName('unmetered'), NetworkCostLevel.unmetered);
      expect(networkCostLevelOfName('metered'), NetworkCostLevel.metered);
      expect(networkCostLevelOfName('offline'), NetworkCostLevel.offline);
      expect(networkCostLevelOfName('unknown'), NetworkCostLevel.unknown);
      expect(networkCostLevelOfName('5g'), NetworkCostLevel.unknown);
      expect(networkCostLevelOfName(null), NetworkCostLevel.unknown);
      expect(networkCostLevelOfName(3), NetworkCostLevel.unknown);
    });

    test('takes the first message and every change after it', () async {
      final cost = ChannelNetworkCost(channel: channel);
      addTearDown(cost.dispose);
      expect(cost.current, NetworkCostLevel.unknown);
      final seen = <NetworkCostLevel>[];
      cost.changes.listen(seen.add);

      await settle();
      expect(cost.current, NetworkCostLevel.metered);

      sink!.success('offline');
      await settle();
      sink!.success('unmetered');
      await settle();
      expect(seen, [
        NetworkCostLevel.metered,
        NetworkCostLevel.offline,
        NetworkCostLevel.unmetered,
      ]);
    });

    test('a native error makes the level unknown', () async {
      final cost = ChannelNetworkCost(channel: channel);
      addTearDown(cost.dispose);
      await settle();
      expect(cost.current, NetworkCostLevel.metered);

      sink!.error(code: 'failed', message: 'no callback');
      await settle();
      expect(cost.current, NetworkCostLevel.unknown);
    });

    test('without a native side the level stays unknown', () async {
      messenger.setMockStreamHandler(channel, null);
      final cost = ChannelNetworkCost(channel: channel);
      addTearDown(cost.dispose);
      await settle();
      expect(cost.current, NetworkCostLevel.unknown);
    });

    test('dispose cancels the native listener', () async {
      final cost = ChannelNetworkCost(channel: channel);
      await settle();
      await cost.dispose();
      await settle();
      expect(cancels, 1);
    });
  });

  group('platform choice', () {
    test('Linux, Android, iOS and the rest', () async {
      final linux = networkCostFor('linux');
      expect(linux, isA<LinuxNetworkCost>());
      await linux.dispose();
      final android = networkCostFor('android');
      expect(android, isA<ChannelNetworkCost>());
      await android.dispose();
      final ios = networkCostFor('ios');
      expect(ios, isA<ChannelNetworkCost>());
      await ios.dispose();
      expect(networkCostFor('windows'), isA<UnsupportedNetworkCost>());
    });

    test('an unsupported platform is unknown and silent', () async {
      const cost = UnsupportedNetworkCost();
      expect(cost.current, NetworkCostLevel.unknown);
      expect(await cost.changes.isEmpty, isTrue);
    });
  });
}
