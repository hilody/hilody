import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/collections/album_tile.dart';
import 'package:kanaru/src/library/ui/collections/artist_tile.dart';
import 'package:kanaru/src/library/ui/songs/song_grid_card.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../library/home/state/fake_home_store.dart';
import '../../support/icon_button_finders.dart';
import 'support/home_host.dart';

/// A store whose Kí ức read waits for [gate] or fails.
class _Store extends FakeHomeStore {
  Completer<void>? memoriesGate;
  bool memoriesFail = false;
  Completer<void>? artistsGate;

  @override
  Future<List<TrackId>> memoryTrackIds(int start, int end, int limit) async {
    final gate = memoriesGate;
    if (gate != null) await gate.future;
    if (memoriesFail) throw StateError('boom');
    return super.memoryTrackIds(start, end, limit);
  }

  @override
  Future<List<String>> recentArtistKeys(int limit) async {
    await artistsGate?.future;
    return super.recentArtistKeys(limit);
  }
}

String _album(String name) => AlbumKey('artist', name).encode();
String _artist(String name) => ArtistKey(name).encode();

/// A library with plays on every shelf.
_Store _full() => _Store()
  ..hasTracksValue = true
  ..newest = DateTime(2026, 12, 8).millisecondsSinceEpoch
  ..recent = FakeHomeStore.ids(1, 5)
  ..added = FakeHomeStore.ids(100, 4)
  ..memories = FakeHomeStore.ids(200, 3)
  ..albumKeys = [_album('Divide'), _album('After Hours')]
  ..artistKeys = [_artist('Ed Sheeran'), _artist('The Weeknd')];

const _titles = [
  'Recently played',
  'Recently added',
  'Memories',
  'Recent albums',
  'Recent artists',
];

void main() {
  testWidgets('five shelves in a fixed order, each with its see-all button', (
    tester,
  ) async {
    final host = await pumpHome(tester, store: _full(), height: 1800);
    final tops = [for (final t in _titles) tester.getTopLeft(find.text(t)).dy];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(tops.toSet(), hasLength(5));
    expect(find.byType(KShelf), findsNWidgets(5));
    expect(byIconButton('See all'), findsNWidgets(5));
    await endHome(tester, host);
  });

  testWidgets('cards are 128 wide on mobile and 150 on desktop', (
    tester,
  ) async {
    var host = await pumpHome(tester, store: _full(), height: 1800);
    expect(tester.getSize(find.byType(SongGridCard).first).width, 128);
    await endHome(tester, host);
    host = await pumpHome(tester, store: _full(), width: 1300, height: 1800);
    expect(tester.getSize(find.byType(SongGridCard).first).width, 150);
    expect(tester.getSize(find.byType(AlbumCard).first).width, 150);
    expect(tester.getSize(find.byType(ArtistCard).first).width, 150);
    await endHome(tester, host);
  });

  testWidgets('the empty state shows only without library songs and plays', (
    tester,
  ) async {
    final host = await pumpHome(
      tester,
      store: _Store()..hasTracksValue = false,
    );
    expect(
      find.text('Nothing here yet. Your music will show up here.'),
      findsOneWidget,
    );
    for (final t in _titles) {
      expect(find.text(t), findsNothing);
    }
    await endHome(tester, host);
  });

  testWidgets('a listener who only streams still gets the five shelves', (
    tester,
  ) async {
    final store = _full()
      ..hasTracksValue = false
      ..added = []
      ..albumKeys = []
      ..artistKeys = [];
    final host = await pumpHome(tester, store: store, height: 1800);
    for (final t in _titles) {
      expect(find.text(t), findsOneWidget);
    }
    expect(find.text('No songs were added in this range.'), findsOneWidget);
    expect(
      find.text('Nothing here yet. Your music will show up here.'),
      findsNothing,
    );
    await endHome(tester, host);
  });

  testWidgets('songs but no plays: Recently added and the hint card only', (
    tester,
  ) async {
    final store = _Store()
      ..hasTracksValue = true
      ..newest = DateTime(2026, 12, 8).millisecondsSinceEpoch
      ..added = FakeHomeStore.ids(100, 3);
    final host = await pumpHome(tester, store: store, height: 1000);
    expect(find.text('Recently added'), findsOneWidget);
    expect(find.byType(KHintCard), findsOneWidget);
    expect(find.text('Listen to a few songs to fill Home'), findsOneWidget);
    expect(find.text('Recently played'), findsNothing);
    expect(find.text('Memories'), findsNothing);
    await endHome(tester, host);
  });

  testWidgets('a finished empty shelf keeps its title and says why', (
    tester,
  ) async {
    final store = _full()
      ..memories = []
      ..albumKeys = []
      ..artistKeys = [];
    final host = await pumpHome(tester, store: store, height: 1800);
    expect(find.text('Memories'), findsOneWidget);
    expect(
      find.text('You did not listen to anything around this day last year.'),
      findsOneWidget,
    );
    expect(
      find.text('No albums from the library listened to yet.'),
      findsOneWidget,
    );
    expect(
      find.text('No artists from the library listened to yet.'),
      findsOneWidget,
    );
    await endHome(tester, host);
  });

  testWidgets('the first read shows six placeholders, round for artists', (
    tester,
  ) async {
    final store = _full()
      ..memoriesGate = Completer<void>()
      ..artistsGate = Completer<void>();
    final host = await pumpHome(
      tester,
      store: store,
      width: 1300,
      height: 1800,
    );
    final artistTiles = find.descendant(
      of: find.byType(KShelf).at(4),
      matching: find.byType(KShelfSkeletonTile),
    );
    expect(
      tester
          .widgetList<KShelfSkeletonTile>(artistTiles)
          .every((t) => t.kind == KShelfSkeletonKind.artist),
      isTrue,
    );
    expect(
      tester
          .widgetList<KShelfSkeletonTile>(
            find.descendant(
              of: find.byType(KShelf).at(2),
              matching: find.byType(KShelfSkeletonTile),
            ),
          )
          .any((t) => t.kind == KShelfSkeletonKind.artist),
      isFalse,
    );
    expect(
      find.descendant(
        of: find.byType(KShelf).at(2),
        matching: find.byType(KShelfSkeletonTile),
      ),
      findsNWidgets(KShelf.skeletonCount),
    );
    expect(find.text('Secret title 200'), findsNothing);
    store.memoriesGate!.complete();
    store.artistsGate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(KShelfSkeletonTile), findsNothing);
    expect(find.text('Secret title 200'), findsOneWidget);
    await endHome(tester, host);
  });

  testWidgets('a failed first read leaves a blank row of the same height', (
    tester,
  ) async {
    final store = _full()..memoriesFail = true;
    final host = await pumpHome(tester, store: store, height: 1800);
    expect(find.text('Memories'), findsOneWidget);
    expect(find.byType(KShelfSkeletonTile), findsNothing);
    expect(find.textContaining('around this day'), findsNothing);
    final rows = find.descendant(
      of: find.byType(KShelf),
      matching: find.byType(ListView),
    );
    expect(
      tester.getSize(rows.at(2)).height,
      tester.getSize(rows.at(1)).height,
    );
    await endHome(tester, host);
  });

  testWidgets('a failed re-read keeps the rows that were shown', (
    tester,
  ) async {
    final store = _full();
    final host = await pumpHome(tester, store: store, height: 1800);
    expect(find.text('Secret title 1'), findsOneWidget);
    final reads = store.reads;
    store.failWith = StateError('boom');
    store.plays.add(null);
    await tester.pumpAndSettle();
    expect(store.reads, greaterThan(reads), reason: 'the re-read ran');
    expect(find.text('Secret title 1'), findsOneWidget);
    expect(find.byType(KShelfSkeletonTile), findsNothing);
    await endHome(tester, host);
  });

  testWidgets('the library check failing leaves nothing under the card', (
    tester,
  ) async {
    final store = _full()..failWith = StateError('boom');
    final host = await pumpHome(tester, store: store);
    expect(find.byType(KShelf), findsNothing);
    expect(find.byType(KEmpty), findsNothing);
    await endHome(tester, host);
  });

  testWidgets('long titles and 200 % text fit at 360 px', (tester) async {
    final host = await pumpHome(
      tester,
      store: _full(),
      width: 360,
      height: 2400,
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(SongGridCard), findsWidgets);
    await endHome(tester, host);
  });

  testWidgets('every shelf row is as high as its cards need', (tester) async {
    final host = await pumpHome(tester, store: _full(), height: 1800);
    const scaler = TextScaler.linear(1);
    final expected = [
      128 + KGridCard.footerExtent(scaler, filled: true, detail: true),
      128 + KGridCard.footerExtent(scaler, filled: true, detail: true),
      128 + KGridCard.footerExtent(scaler, filled: true, detail: true),
      128 + KGridCard.footerExtent(scaler, filled: true),
      128 + KGridCard.footerExtent(scaler),
    ];
    for (var i = 0; i < 5; i++) {
      final row = find.descendant(
        of: find.byType(KShelf).at(i),
        matching: find.byType(ListView),
      );
      expect(
        tester.getSize(row).height,
        closeTo(expected[i], 0.01),
        reason: '$i',
      );
    }
    // The cards fill their row: no overflow was reported.
    expect(tester.takeException(), isNull);
    await endHome(tester, host);
  });
}
