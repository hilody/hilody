import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/playback/ui/track_block.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/state/player_controller.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/queue/queue_list.dart';
import 'package:hilody/src/playback/ui/queue/queue_row_hooks.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../support/blocked_source_support.dart';
import '../../support/fake_local_copies.dart';
import 'queue_test_support.dart';

/// Rows: 0 and 1 played, 2 current, 3-5 upcoming.
/// Track 0 and 3 are online (inst-1), 4 is online (inst-2), the rest files.
class _Infos extends CountingLoader {
  @override
  Future<List<TrackInfo>> call(List<TrackId> ids) async => [
    for (final id in ids)
      switch (id.value) {
        0 => onlineSong(id: 0, title: 'Shape of You'),
        2 => onlineSong(id: 2, title: 'Levitating'),
        3 => onlineSong(id: 3, title: 'Bad Guy'),
        4 => onlineSong(id: 4, install: 'inst-2', title: 'Uptown Funk'),
        _ => fakeInfo(id),
      },
  ];
}

class _Player extends Fake implements PlayerController {
  final played = <int>[];

  @override
  Future<void> playEntry(int entryId) async => played.add(entryId);
}

/// The [KMediaCard] of the row with [title].
KMediaCard _card(WidgetTester tester, String title) => tester
    .widgetList<KMediaCard>(find.byType(KMediaCard))
    .firstWhere((c) => c.title == title);

void main() {
  late _Player player;
  late ProviderContainer container;

  Future<void> pump(
    WidgetTester tester, {
    RemoteSources? sources,
    CloudAvailability availability = CloudAvailability.removed,
    void Function(String)? reAdd,
    QueueRowSelection? selection,
    LocalCopies? copies,
  }) async {
    player = _Player();
    container = await pumpFakeQueue(
      tester,
      QueueList(size: QueueRowSize.mobile, selection: selection),
      view: fakeView(6, current: 2),
      loader: _Infos(),
      overrides: [
        ...blockedSourceOverrides(),
        if (copies != null) localCopiesProvider.overrideWithValue(copies),
        if (reAdd != null) ...[
          cloudAccountResolverProvider.overrideWithValue(
            (_, _) => (
              uid: 'old',
              kind: 'webdav',
              name: 'NAS',
              availability: availability,
              block: null,
              refreshesSongs: false,
            ),
          ),
          openCloudAccountReAddProvider.overrideWithValue(
            (_, uid) => reAdd(uid),
          ),
        ],
        playerControllerProvider.overrideWithValue(player),
      ],
    );
    if (sources != null) {
      container.read(testSourcesProvider.notifier).set(sources);
      await tester.pump();
    }
  }

  testWidgets('a dimmed unreachable upcoming cloud row still plays on tap', (
    t,
  ) async {
    await pump(t, availability: CloudAvailability.unreachable, reAdd: (_) {});
    expect(_card(t, 'Song 5').dimmed, isTrue);
    await t.tap(find.text('Song 5').first);
    await t.pump();
    expect(player.played, [6]);
  });

  testWidgets('an offline cloud row with a local copy plays on tap', (t) async {
    await pump(
      t,
      availability: CloudAvailability.offline,
      reAdd: (_) {},
      copies: FakeLocalCopies()
        ..ready = {5: const LocalCopyFile(fileName: '5.flac', format: 'flac')},
    );
    expect(_card(t, 'Song 5').dimmed, isFalse);
    expect(_card(t, 'Song 1').dimmed, isTrue);
    await t.tap(find.text('Song 5').first);
    await t.pump();
    expect(player.played, [6]);
  });

  testWidgets('deleted cloud account offers re-add instead of playing', (
    t,
  ) async {
    String? opened;
    await pump(t, reAdd: (id) => opened = id);
    await t.tap(find.text('Song 5').first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('NAS was deleted'), findsOneWidget);
    await t.tap(find.text('Add again'));
    expect(opened, 'old');
  });
  RemoteSources both() => RemoteSources({
    'inst-1': sourceEntry('Audius', live: false),
    'inst-2': sourceEntry('ZingMP3', locked: true),
  });

  testWidgets('rows that play look as before, online ones name the source', (
    tester,
  ) async {
    await pump(tester);
    expect(_card(tester, 'Bad Guy').line3, 'Divide');
    expect(_card(tester, 'Bad Guy').broken, isFalse);
    expect(_card(tester, 'Bad Guy').semanticsNote, 'Source: Audius');
    expect(_card(tester, 'Song 5').semanticsNote, isNull);
  });

  testWidgets('removed and locked upcoming rows say why in line 3', (
    tester,
  ) async {
    await pump(tester, sources: both());
    final removed = _card(tester, 'Bad Guy');
    expect(removed.line3, 'Plugin removed · Audius');
    expect(removed.broken, isTrue);
    expect(removed.dimmed, isTrue);
    final locked = _card(tester, 'Uptown Funk');
    expect(locked.line3, 'ZingMP3');
    expect(locked.broken, isFalse);
    expect(locked.dimmed, isTrue);
  });

  testWidgets('a played row that is also locked is simply dimmed', (
    tester,
  ) async {
    await pump(
      tester,
      sources: RemoteSources({'inst-1': sourceEntry('Audius', locked: true)}),
    );
    final played = _card(tester, 'Shape of You');
    expect(played.dimmed, isTrue);
    expect(played.broken, isFalse);
  });

  testWidgets('the state follows the plugin while the queue is open', (
    tester,
  ) async {
    await pump(tester, sources: both());
    container.read(testSourcesProvider.notifier).set(availableSources());
    await tester.pump();
    expect(_card(tester, 'Bad Guy').broken, isFalse);
    expect(_card(tester, 'Bad Guy').dimmed, isFalse);
  });

  group('tap', () {
    testWidgets('a blocked upcoming row says so and plays nothing', (
      tester,
    ) async {
      await pump(tester, sources: both());
      await tester.tap(find.text('Bad Guy'));
      await tester.pump();
      expect(find.text('Plugin Audius was removed.'), findsOneWidget);
      expect(player.played, isEmpty);
    });

    testWidgets('a locked one says the Free sentence', (tester) async {
      await pump(tester, sources: both());
      await tester.tap(find.text('Uptown Funk'));
      await tester.pump();
      expect(
        find.text('The Free version uses 2 music sources. Pro has no limit.'),
        findsOneWidget,
      );
      expect(player.played, isEmpty);
    });

    testWidgets('a row that plays is played', (tester) async {
      await pump(tester, sources: both());
      await tester.tap(find.text('Song 5'));
      await tester.pump();
      expect(player.played, [6]);
    });

    testWidgets('the current row still does nothing, blocked or not', (
      tester,
    ) async {
      await pump(tester, sources: both());
      await tester.tap(find.text('Levitating'));
      await tester.pump();
      expect(player.played, isEmpty);
      expect(find.textContaining('was removed'), findsNothing);
    });

    testWidgets('while selecting, a tap selects instead', (tester) async {
      final picked = <TrackId>[];
      await pump(
        tester,
        sources: both(),
        selection: QueueRowSelection(
          isSelected: (id) => Provider<bool>((ref) => false),
          selecting: Provider<bool>((ref) => true),
          onSelect: (item, {range = false}) => picked.add(item.trackId),
        ),
      );
      await tester.tap(find.text('Bad Guy'));
      await tester.pump();
      expect(picked, [TrackId(3)]);
      expect(find.text('Plugin Audius was removed.'), findsNothing);
      expect(player.played, isEmpty);
    });
  });

  testWidgets('a row whose info has not arrived yet shows no state', (
    tester,
  ) async {
    player = _Player();
    container = await pumpFakeQueue(
      tester,
      const QueueList(size: QueueRowSize.mobile),
      view: fakeView(6, current: 2),
      loader: _Slow(),
      overrides: [
        ...blockedSourceOverrides(),
        playerControllerProvider.overrideWithValue(player),
      ],
    );
    container.read(testSourcesProvider.notifier).set(both());
    await tester.pump();
    final waiting = tester
        .widgetList<KMediaCard>(find.byType(KMediaCard))
        .where((c) => c.loading);
    expect(waiting, isNotEmpty);
    for (final c in waiting) {
      expect(c.broken, isFalse);
      expect(c.semanticsNote, isNull);
    }
  });
}

/// Never answers: every row stays a skeleton.
class _Slow extends CountingLoader {
  @override
  Future<List<TrackInfo>> call(List<TrackId> ids) =>
      Completer<List<TrackInfo>>().future;
}
