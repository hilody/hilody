import 'package:drift/drift.dart' show Value;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/ui/detail/detail_header.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/state/browse/detail_providers.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import 'support/detail_fixture.dart';
import 'support/library_harness.dart';

Future<(LibraryHarness, List<int>)> _pump(WidgetTester tester) async {
  final h = await pumpLibrary(tester, initial: '/library/songs', height: 900);
  final ids = await addAlbum(h, 'Divide', 'Ed');
  await h.settle(tester);
  h.router.push(_location('Divide', 'Ed'));
  await _io(tester, h);
  return (h, ids);
}

String _location(String album, String artist) =>
    LibraryLocations.album(AlbumKey.decode(albumId(album, artist))!);

Future<void> _io(WidgetTester tester, LibraryHarness h) async {
  await h.settle(tester);
  await tester.pump(const Duration(milliseconds: 400));
  await h.settle(tester);
}

/// What a saved edit does to the rows: new album keys, one write.
Future<void> _move(
  WidgetTester tester,
  LibraryHarness h,
  Map<String, List<int>> to,
) => pumpFuture(
  tester,
  h.db.transaction(() async {
    for (final MapEntry(:key, :value) in to.entries) {
      final [album, artist] = key.split('/');
      final k = AlbumKey.decode(albumId(album, artist))!;
      await (h.db.update(h.db.tracks)..where((t) => t.id.isIn(value))).write(
        TracksCompanion(
          album: Value(album),
          albumTitleKey: Value(k.titleKey),
          albumArtistKey: Value(k.artistKey),
        ),
      );
    }
  }),
);

/// Back leaves to where the album was opened from: nothing was stacked.
Future<void> _back(WidgetTester tester, LibraryHarness h) async {
  h.router.pop();
  await _io(tester, h);
  expect(h.location, '/library/songs');
}

void main() {
  for (final (name, to) in const [
    ('renamed', 'Deluxe/Ed'),
    ('another album artist', 'Divide/Zed'),
  ]) {
    testWidgets('the page follows its album: $name', (tester) async {
      final (h, ids) = await _pump(tester);
      await _move(tester, h, {to: ids});
      for (var i = 0; i < 20; i++) {
        await settleIo(tester, rounds: 1, step: const Duration(seconds: 1));
        expect(find.byType(DetailNotFound), findsNothing);
      }
      final [album, artist] = to.split('/');
      expect(h.location, _location(album, artist));
      expect(find.text(album), findsOneWidget);
      await _back(tester, h);
    });
  }

  testWidgets('a write that keeps the songs does not emit their ids again', (
    tester,
  ) async {
    final (h, ids) = await _pump(tester);
    var emitted = 0;
    final sub = ProviderScope.containerOf(tester.element(find.text('Divide 1')))
        .listen(
          albumSongIdsProvider(AlbumKey.decode(albumId('Divide', 'Ed'))!),
          (_, _) => emitted++,
        );
    addTearDown(sub.close);
    await pumpFuture(
      tester,
      (h.db.update(h.db.tracks)..where((t) => t.id.equals(ids.first))).write(
        const TracksCompanion(title: Value('Renamed')),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await settleIo(tester, rounds: 1, step: const Duration(seconds: 1));
    }
    expect(emitted, 0);
  });

  testWidgets('renamed from its own menu and edit screen', (tester) async {
    final (h, _) = await _pump(tester);
    unawaited(
      openAlbumMenu(
        tester.element(find.text('Divide 1')),
        AlbumKey.decode(albumId('Divide', 'Ed'))!,
      ),
    );
    await _io(tester, h);
    for (final row in const ['Advanced', 'Edit album info']) {
      await tester.tap(find.text(row));
      await _io(tester, h);
    }
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey(TrackEditField.album)),
        matching: find.byType(TextField),
        matchRoot: true,
      ),
      'Deluxe',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await _io(tester, h);
    await _io(tester, h);
    expect(find.byType(DetailNotFound), findsNothing);
    expect(h.location, _location('Deluxe', 'Ed'));
    expect(find.text('Divide 1'), findsOneWidget);
    await _back(tester, h);
  });

  testWidgets('joining another album shows that one', (tester) async {
    final (h, ids) = await _pump(tester);
    await pumpFuture(tester, addAlbum(h, 'Plus', 'Ed'));
    await _move(tester, h, {'Plus/Ed': ids});
    await _io(tester, h);
    expect(h.location, _location('Plus', 'Ed'));
    await _back(tester, h);
  });

  testWidgets('a split album keeps the page while songs stay', (tester) async {
    final (h, ids) = await _pump(tester);
    await _move(tester, h, {'Plus/Ed': ids.sublist(1)});
    await _io(tester, h);
    expect(h.location, _location('Divide', 'Ed'));
    expect(find.text('Divide 1'), findsOneWidget);
  });

  testWidgets('songs gone to several albums: the one with most of them', (
    tester,
  ) async {
    final (h, ids) = await _pump(tester);
    await _move(tester, h, {
      'Abbey/Ed': ids.sublist(0, 1),
      'Plus/Ed': ids.sublist(1),
    });
    await _io(tester, h);
    expect(h.location, _location('Plus', 'Ed'));
    await _back(tester, h);
  });

  testWidgets('removed songs leave the page not found', (tester) async {
    final (h, _) = await _pump(tester);
    await pumpFuture(
      tester,
      h.db
          .update(h.db.tracks)
          .write(const TracksCompanion(excludedAt: Value(1))),
    );
    await _io(tester, h);
    expect(find.byType(DetailNotFound), findsOneWidget);
    expect(h.location, _location('Divide', 'Ed'));
  });

  testWidgets('a covered page follows once it is on top again', (tester) async {
    final (h, ids) = await _pump(tester);
    h.router.push(LibraryLocations.savedQueues);
    await _io(tester, h);
    await _move(tester, h, {'Deluxe/Ed': ids});
    await _io(tester, h);
    expect(h.location, LibraryLocations.savedQueues);
    h.router.pop();
    await _io(tester, h);
    expect(h.location, _location('Deluxe', 'Ed'));
    await _back(tester, h);
  });
}
