import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/home/home_windows.dart';
import 'package:kanaru/src/library/state/home/home_shelf_providers.dart';
import 'package:kanaru/src/library/ui/collections/album_tile.dart';
import 'package:kanaru/src/library/ui/history/history_locations.dart';
import 'package:kanaru/src/library/ui/songs/song_grid_card.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/screens/home/ui/added_window_chips.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../library/home/state/fake_home_store.dart';
import '../../support/blocked_source_support.dart';
import '../../support/fake_playback_commands.dart';
import '../../support/icon_button_finders.dart';
import 'support/home_host.dart';

/// Ids from 500 up are online songs (of an installed, live plugin).
class _MixedStore extends FakeHomeStore {
  @override
  Future<List<TrackInfo>> trackInfos(List<TrackId> ids) async => [
    for (final id in ids)
      id.value >= 500
          ? onlineSong(id: id.value, title: 'Online ${id.value}')
          : fakeInfo(id.value),
  ];
}

FakeHomeStore _store() => _MixedStore()
  ..hasTracksValue = true
  ..newest = DateTime(2026, 12, 8).millisecondsSinceEpoch
  ..bounds = (
    first: DateTime(2026, 11, 1).millisecondsSinceEpoch,
    last: DateTime(2026, 12, 8).millisecondsSinceEpoch,
  )
  ..recent = [TrackId(1), TrackId(500), TrackId(2), TrackId(501)]
  ..added = FakeHomeStore.ids(100, 4)
  ..memories = FakeHomeStore.ids(200, 3)
  ..albumKeys = [AlbumKey('ed sheeran', 'divide').encode()]
  ..artistKeys = [ArtistKey('ed sheeran').encode()];

PlayTracksCall _played(HomeHost host) =>
    host.playback.calls.single as PlayTracksCall;

void main() {
  testWidgets('a tap plays the shelf from that card, local and online mixed', (
    tester,
  ) async {
    final host = await pumpHome(tester, store: _store(), height: 1800);
    await tester.tap(find.text('Online 500'));
    await tester.pump();
    final call = _played(host);
    expect(call.tracks, [TrackId(1), TrackId(500), TrackId(2), TrackId(501)]);
    expect(call.startIndex, 1);
    expect(call.context.kind, PlayContextKind.home);
    expect(call.context.ref, 'recent');
    expect(call.context.label, 'Recently played');
    await endHome(tester, host);
  });

  testWidgets('every song shelf names itself in the play context', (
    tester,
  ) async {
    final host = await pumpHome(tester, store: _store(), height: 1800);
    await tester.tap(find.text('Secret title 101'));
    await tester.pump();
    expect(_played(host).context.ref, 'added');
    expect(_played(host).startIndex, 1);
    host.playback.calls.clear();
    await tester.tap(find.text('Secret title 200'));
    await tester.pump();
    expect(_played(host).context.ref, 'memories');
    expect(_played(host).context.label, 'Memories');
    await endHome(tester, host);
  });

  testWidgets('song cards take no part in the library selection', (
    tester,
  ) async {
    // The long press then opens the song menu (covered with a real database
    // in `song_grid_card_test.dart`) and never selects.
    final host = await pumpHome(tester, store: _store(), height: 1800);
    final cards = tester.widgetList<SongGridCard>(find.byType(SongGridCard));
    expect(cards, isNotEmpty);
    expect(cards.every((c) => !c.selectable), isTrue);
    await endHome(tester, host);
  });

  testWidgets('the playing song is announced as now playing', (tester) async {
    final handle = tester.ensureSemantics();
    final host = await pumpHome(
      tester,
      store: _store(),
      height: 1800,
      current: {TrackId(1)},
    );
    final node = tester.getSemantics(find.byType(KGridCard).first);
    expect(node.value, 'Now playing');
    handle.dispose();
    await endHome(tester, host);
  });

  testWidgets('an album card pushes its page and Back returns to Home', (
    tester,
  ) async {
    final host = await pumpHome(tester, store: _store(), height: 1800);
    await tester.tap(find.byType(AlbumCard));
    await tester.pumpAndSettle();
    expect(find.textContaining('page /library/albums/'), findsOneWidget);
    host.router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Recent albums'), findsOneWidget);
    await endHome(tester, host);
  });

  testWidgets('titles and › open their pages', (tester) async {
    final host = await pumpHome(tester, store: _store(), height: 1800);
    Future<void> opens(Finder tap, String location) async {
      await tester.tap(tap);
      await tester.pumpAndSettle();
      expect(find.text('page $location'), findsOneWidget, reason: location);
      host.router.pop();
      await tester.pumpAndSettle();
    }

    await opens(find.text('Recently played'), HistoryLocations.history);
    await opens(byIconButton('See all').at(0), HistoryLocations.history);
    await opens(find.text('Memories'), '/home/memories');
    await opens(find.text('Recent albums'), '/home/albums');
    await opens(find.text('Recent artists'), '/home/artists');
    await opens(byIconButton('See all').at(4), '/home/artists');
    await endHome(tester, host);
  });

  testWidgets('Recently added opens its page on the chip in force', (
    tester,
  ) async {
    final host = await pumpHome(tester, store: _store(), height: 1800);
    // Newest song 1 day old: the default chip is 3 days (1 day is "today").
    final choice = host.container.read(effectiveAddedChoiceProvider).value!;
    await tester.tap(find.text('Recently added'));
    await tester.pumpAndSettle();
    expect(find.text('page /home/added?window=${choice.slug}'), findsOneWidget);
    await endHome(tester, host);
  });

  testWidgets('the chips pick the window and the shelf is read again', (
    tester,
  ) async {
    final store = _store();
    final host = await pumpHome(tester, store: store, height: 1800);
    expect(find.byType(AddedWindowChips), findsOneWidget);
    final before = store.calls.where((c) => c.startsWith('added')).length;
    await tester.ensureVisible(find.text('30 days'));
    await tester.tap(find.text('30 days'));
    await tester.pumpAndSettle();
    expect(
      host.container.read(addedWindowChoiceProvider).picked,
      const HomeAddedPreset(HomeAddedWindow.day30),
    );
    expect(
      store.calls.where((c) => c.startsWith('added')).length,
      greaterThan(before),
    );
    expect(find.text('Secret title 100'), findsOneWidget);
    await endHome(tester, host);
  });

  testWidgets('a song of a removed plugin does not start playing', (
    tester,
  ) async {
    final host = await pumpHome(tester, store: _store(), height: 1800);
    host.container.read(testSourcesProvider.notifier).set(removedSources());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Online 500'));
    await tester.pump();
    expect(host.playback.calls, isEmpty);
    await endHome(tester, host);
  });

  testWidgets('with the right panel open the row is narrower, not wider', (
    tester,
  ) async {
    final wide = await pumpHome(tester, store: _store(), width: 1300);
    final full = tester.getSize(find.byType(ListView).first).width;
    await endHome(tester, wide);
    final narrow = await pumpHome(tester, store: _store(), width: 900);
    expect(tester.getSize(find.byType(ListView).first).width, lessThan(full));
    await endHome(tester, narrow);
  });
}
