import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/playback_loading.dart';
import 'package:kanaru/src/shell/ui/playback_loading_announcer.dart';
import 'package:kanaru/src/shell/ui/playback_notice_listener.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/support/fake_remote_playback.dart';
import '../support/async_settle.dart';
import '../playback/support/ui_host.dart';

PlaybackLoading _state(int entry, {bool shown = true}) =>
    PlaybackLoading(entryId: entry, kind: LoadingKind.opening, shown: shown);

void main() {
  group('when it speaks', () {
    late List<String> said;
    late String? title;
    late PlaybackLoadingAnnouncer announcer;

    setUp(() {
      said = [];
      title = 'Shape of You';
      announcer = PlaybackLoadingAnnouncer(
        title: () async => title,
        say: said.add,
      );
    });

    Future<void> feed(PlaybackLoading l) async {
      announcer.onLoading(l);
      await Future<void>.delayed(Duration.zero);
    }

    test('once when shown, nothing while it stays shown', () async {
      await feed(_state(1, shown: false));
      expect(said, isEmpty);
      await feed(_state(1));
      await feed(_state(1));
      expect(said, ['Shape of You']);
    });

    test('again for a new entry while shown', () async {
      await feed(_state(1));
      title = 'Blinding Lights';
      await feed(_state(2));
      expect(said, ['Shape of You', 'Blinding Lights']);
    });

    test('nothing when the sound comes', () async {
      await feed(_state(1));
      await feed(PlaybackLoading.none);
      expect(said, ['Shape of You']);
    });

    test('a later load of the same entry is a new one', () async {
      await feed(_state(1));
      await feed(PlaybackLoading.none);
      await feed(_state(1));
      expect(said, ['Shape of You', 'Shape of You']);
    });

    test('no word when the sound came while the title was read', () async {
      announcer.onLoading(_state(1));
      announcer.onLoading(PlaybackLoading.none);
      await Future<void>.delayed(Duration.zero);
      expect(said, isEmpty);
    });

    test('opening to stalled for the same entry still speaks once', () async {
      announcer.onLoading(_state(1));
      announcer.onLoading(
        const PlaybackLoading(
          entryId: 1,
          kind: LoadingKind.stalled,
          shown: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(said, ['Shape of You']);
    });

    test('no word without a title', () async {
      title = null;
      await feed(_state(1));
      expect(said, isEmpty);
    });
  });

  testWidgets('the shell speaks "Loading {title}" once per shown load', (
    tester,
  ) async {
    final spoken = <String>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        final map = message as Map<Object?, Object?>?;
        if (map?['type'] == 'announce') {
          spoken.add(
            (map!['data']! as Map<Object?, Object?>)['message']! as String,
          );
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(
            SystemChannels.accessibility,
            null,
          ),
    );
    final host = await pumpWithPlayer(
      tester,
      const PlaybackNoticeListener(child: Text('page')),
      play: false,
      remoteTracks: 2,
      remote: FakeRemotePlayback(),
    );
    host.h.engine.holdSound = true;
    await host.run(tester, host.h.play);
    expect(spoken, isEmpty, reason: 'nothing before 0.5 s of silence');

    await host.run(
      tester,
      () async =>
          host.h.loadingTicker.fireFor(const Duration(milliseconds: 500)),
    );
    expect(host.h.c.loadingNow.shown, true);
    // The title comes from the database, in real time.
    await pumpUntil(tester, () => spoken.isNotEmpty, what: 'the announcement');
    expect(spoken.length, 1);
    expect(spoken.single, startsWith('Loading '));

    host.h.engine.setSounding(true);
    await host.run(tester, () async {});
    expect(spoken.length, 1, reason: 'nothing when the sound comes');
    // Nothing left running (the title read has a timeout).
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the shell going away during the title read throws nothing', (
    tester,
  ) async {
    final host = await pumpWithPlayer(
      tester,
      const PlaybackNoticeListener(child: Text('page')),
      play: false,
      remoteTracks: 2,
      remote: FakeRemotePlayback(),
    );
    host.h.engine.holdSound = true;
    await host.run(tester, host.h.play);
    host.h.loadingTicker.fireFor(const Duration(milliseconds: 500));
    // The shell leaves before the title read has answered.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(pumpEventQueue);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });
}
