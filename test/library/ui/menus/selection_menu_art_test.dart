import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/media/domain/track_art.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/state/remote_covers_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/fake_remote_covers.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';
import '../../browse/support/library_fixture.dart';
import 'menu_fixtures.dart';

/// 12 songs: the first two share an album, the third has no cover, the fourth
/// is an online song with a picture of its own.
Future<(ProviderContainer, List<TrackId>)> _songs({
  bool failRows = false,
}) async {
  final db = openTestDb();
  addTearDown(db.close);
  final local = await addSource(db, name: 'Music');
  final plugin = await addSource(
    db,
    kind: SourceKind.plugin,
    name: 'Audius',
    root: 'audius',
  );
  final ids = <TrackId>[];
  for (var i = 0; i < 12; i++) {
    final online = i == 3;
    ids.add(
      TrackId(
        await addLibraryTrack(
          db,
          source: online ? plugin : local,
          locator: 's$i',
          title: 'Song $i',
          artists: ['Ed Sheeran'],
          album: i < 2 ? 'Divide' : 'Album $i',
          coverKey: i == 2 || online ? null : '0$i/${'a' * 32}',
          status: online ? TrackStatus.remote : TrackStatus.present,
        ),
      ),
    );
  }
  await (db.update(db.tracks)..where((t) => t.id.equals(ids[3].value))).write(
    const TracksCompanion(coverUrl: Value('https://img.example/x.jpg')),
  );
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      if (failRows)
        trackRowLoaderProvider.overrideWithValue(
          (ids) async => throw StateError('rows'),
        ),
    ],
  );
  addTearDown(container.dispose);
  return (container, ids);
}

Future<MenuSpec> _spec(ProviderContainer container, List<TrackId> ids) {
  container.read(librarySelectionProvider.notifier).selectAll(ids);
  return selectionMenuSpec(container, env());
}

Future<void> _pumpHeader(WidgetTester tester, MenuHeader header) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appPathsProvider.overrideWithValue(
          TestAppPaths.under(Directory('/nonexistent'), create: false),
        ),
        remoteCoversProvider.overrideWithValue(FakeRemoteCovers()),
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: Scaffold(body: MenuHeaderView(header: header)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  test('covers: the first 4 selected songs, in selection order', () async {
    for (final n in [1, 2, 3, 4, 12]) {
      final (container, ids) = await _songs();
      // Picked from the end, so selection order is not id order.
      final picked = ids.take(n).toList().reversed.toList();
      final covers = (await _spec(container, picked)).header.autoCovers;
      final rows = await container.read(trackRowLoaderProvider)(
        picked.take(4).toList(),
      );
      expect(covers, [for (final r in rows) TrackArt.of(r)], reason: '$n');
      expect(covers, hasLength(n > 4 ? 4 : n), reason: '$n');
    }
  });

  test('covers: no-cover, online and same-album songs stay one each', () async {
    final (container, ids) = await _songs();
    final covers = (await _spec(container, ids)).header.autoCovers;
    expect(covers[0].seed, covers[1].seed, reason: 'same album');
    expect(covers[0].coverKey, isNot(covers[1].coverKey));
    expect(covers[2].coverKey, isNull);
    expect(covers[2].remote, isNull);
    expect(covers[3].remote?.url, 'https://img.example/x.jpg');
  });

  test(
    'rows that cannot be read leave the icon tile, menu still built',
    () async {
      final (container, ids) = await _songs(failRows: true);
      final spec = await _spec(container, ids);
      expect(spec.header.autoCovers, isEmpty);
      expect(spec.header.tileIcon, KIcons.multiSelect);
      expect(spec.header.title, '12 songs selected');
    },
  );

  testWidgets('the header draws 1 to 4 covers with 2 dp between them', (
    tester,
  ) async {
    const arts = [
      TrackArt.local(coverKey: null, seed: 'a'),
      TrackArt.local(coverKey: null, seed: 'b'),
      TrackArt.local(coverKey: null, seed: 'c'),
      TrackArt.local(coverKey: null, seed: 'd'),
    ];
    // Left, top, width, height of each tile of the 56 dp picture.
    const boxes = {
      1: [Rect.fromLTWH(0, 0, 56, 56)],
      2: [Rect.fromLTWH(0, 0, 27, 56), Rect.fromLTWH(29, 0, 27, 56)],
      3: [
        Rect.fromLTWH(0, 0, 27, 56),
        Rect.fromLTWH(29, 0, 27, 27),
        Rect.fromLTWH(29, 29, 27, 27),
      ],
      4: [
        Rect.fromLTWH(0, 0, 27, 27),
        Rect.fromLTWH(29, 0, 27, 27),
        Rect.fromLTWH(0, 29, 27, 27),
        Rect.fromLTWH(29, 29, 27, 27),
      ],
    };
    for (final MapEntry(key: n, value: rects) in boxes.entries) {
      await _pumpHeader(
        tester,
        MenuHeader(
          image: MenuImage.tile,
          title: 'Selection',
          autoCovers: arts.take(n).toList(),
          tileIcon: KIcons.multiSelect,
        ),
      );
      expect(find.byIcon(KIcons.multiSelect), findsNothing, reason: '$n');
      if (n == 1) {
        expect(find.byType(KCoverMosaic), findsNothing);
        final cover = find.byType(TrackCover);
        expect(tester.getSize(cover), const Size(56, 56));
        continue;
      }
      // No note icon in a small tile.
      expect(find.byIcon(KIcons.songs), findsNothing, reason: '$n');
      final mosaic = find.byType(KCoverMosaic);
      expect(
        tester.widget<KCoverMosaic>(mosaic).radius,
        const BorderRadius.all(Radius.circular(10)),
      );
      final origin = tester.getTopLeft(mosaic);
      final tiles = find.descendant(
        of: mosaic,
        matching: find.byType(ClipRect),
      );
      for (var i = 0; i < n; i++) {
        expect(
          tester.getRect(tiles.at(i)),
          rects[i].shift(origin),
          reason: '$n:$i',
        );
        final fill = tester.widget<ColoredBox>(
          find.descendant(of: tiles.at(i), matching: find.byType(ColoredBox)),
        );
        expect(
          fill.color,
          KCoverPlaceholderColors.of(arts[i].seed, Brightness.light).fill,
          reason: '$n:$i keeps its own seed',
        );
      }
    }
  });

  testWidgets('no covers: the icon tile', (tester) async {
    await _pumpHeader(
      tester,
      const MenuHeader(
        image: MenuImage.tile,
        title: 'Selection',
        tileIcon: KIcons.multiSelect,
      ),
    );
    expect(find.byIcon(KIcons.multiSelect), findsOneWidget);
    expect(find.byType(TrackCover), findsNothing);
  });
}
