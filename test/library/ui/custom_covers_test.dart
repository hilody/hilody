import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderContainer, ProviderSubscription;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/custom_covers_store.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/browse/custom_cover_index_providers.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/library/state/shown_cover_provider.dart';
import 'package:hilody/src/library/ui/browse/item_covers.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/media/domain/cover_colors.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/playback/state/cover_providers.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/async_settle.dart';
import '../../support/fake_cover_importer.dart';
import 'support/detail_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';
import '../../support/icon_button_finders.dart';

/// A 1x1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

final _zed = ArtistKey('zed').encode();

Future<LibraryHarness> _pump(
  WidgetTester tester, {
  String initial = '/library/albums',
  List<Override> overrides = const [],
}) async {
  final h = await pumpLibrary(
    tester,
    initial: initial,
    overrides: [
      coverImporterProvider.overrideWithValue(FakeCoverImporter()),
      ...overrides,
    ],
  );
  await addAlbum(h, 'Blue', 'Zed', year: 2001, coverKey: 'aaaaaaaaaaaaaaaa');
  await addAlbum(h, 'Amber', 'Yan', year: 2010, coverKey: 'bbbbbbbbbbbbbbbb');
  await addAlbum(h, 'Coral', 'Xi', year: 1999);
  await h.settle(tester);
  return h;
}

/// Waits for [done] (a cover change). It waits for the change to finish: the
/// listeners and lists reload on fake-time timers, and the store reads and
/// deletes files in real time, so each round steps the fake clock and lets the
/// real event loop run. Callers then wait for what they assert; no fixed
/// number of rounds stands in for the file I/O.
Future<void> _untilDone(WidgetTester tester, Future<void> done) async {
  var finished = false;
  unawaited(done.whenComplete(() => finished = true));
  await pumpUntil(
    tester,
    () => finished,
    step: const Duration(seconds: 2),
    // Far past what the real timeout allows: the file work takes real time, so
    // that is the bound, not a number of rounds.
    maxFake: const Duration(days: 1),
    what: 'cover change done',
  );
  await done;
}

/// Waits until Blue's file answer arrived: the index lists Blue and its shown
/// cover is no longer loading (before the index lists it, the cover is the
/// source one). A negative assert after it tests the answer, not a missing one.
Future<void> _untilBlueAnswered(WidgetTester tester, LibraryHarness h) async {
  final query = (
    item: (kind: CustomCoverKind.album, itemKey: albumId('Blue', 'Zed')),
    automaticCoverKey: 'aaaaaaaaaaaaaaaa',
  );
  await pumpUntil(
    tester,
    () =>
        (h.container
                .read(customCoverIndexProvider(CustomCoverKind.album))
                .value
                ?.contains(query.item.itemKey) ??
            false) &&
        h.container.read(shownCoverProvider(query)) is! ShownCoverLoading,
    what: 'the file answer for Blue',
  );
  // One frame so the tiles rebuild from that answer.
  await tester.pump();
}

/// Waits until exactly [count] [T] covers on screen show a custom file.
Future<void> _untilCustom<T extends Widget>(WidgetTester tester, int count) =>
    pumpUntil(
      tester,
      () => _images<T>(tester).where(_isCustom).length == count,
      what: '$count custom $T cover(s) shown',
    );

/// Waits until the page tint palette is exactly [color].
Future<void> _untilTint(WidgetTester tester, Color color) =>
    pumpUntil(tester, () {
      final palette = _tintPalette(tester);
      return palette != null && palette.length == 1 && palette.first == color;
    }, what: 'page tint is $color');

/// Gives the album or artist [itemKey] a custom cover, as the picker will.
Future<void> _choose(
  WidgetTester tester,
  LibraryHarness h,
  CustomCoverKind kind,
  String itemKey,
) async {
  final dir = h.container.read(appPathsProvider).dataDir;
  final src = File('${dir.path}/pick.png')..writeAsBytesSync(_png);
  final done = h.container
      .read(customCoverControllerProvider)
      .changeCover(kind, itemKey, CoverChoice.file(src))
      .then((change) => change.release());
  await _untilDone(tester, done);
}

Future<void> _remove(
  WidgetTester tester,
  LibraryHarness h,
  CustomCoverKind kind,
  String itemKey,
) async {
  // Not in runAsync: the database waits on the lists' reloads, which run in
  // the test's fake time; settle lets both move.
  final done = h.container
      .read(customCoverControllerProvider)
      .removeCover(kind, itemKey);
  await _untilDone(tester, done);
}

/// Image of the [KCover] inside each [T] on screen, in order.
List<ImageProvider?> _images<T extends Widget>(WidgetTester tester) => [
  for (final c in tester.widgetList<T>(find.byType(T)))
    tester
        .widget<KCover>(
          find.descendant(of: find.byWidget(c), matching: find.byType(KCover)),
        )
        .image,
];

bool _isCustom(ImageProvider? image) =>
    image is FileImage && image.file.path.contains('custom_covers');

/// Colours that differ per cover: the tracks' cover (`aaaa…`) is red, a
/// custom cover (`ab/…`) is blue.
const _trackTint = Color(0xFFCC3322);
const _customTint = Color(0xFF2233CC);

final _distinctColors = coverColorsProvider.overrideWith(
  (ref, key) => Stream.value(
    key.startsWith('ab/')
        ? const CoverColors(seed: 0xFF2233CC, palette: [0xFF2233CC])
        : const CoverColors(seed: 0xFFCC3322, palette: [0xFFCC3322]),
  ),
);

/// Palette handed to the page tint, null while none (or still loading).
List<Color>? _tintPalette(WidgetTester tester) => tester
    .widget<CoverTintBackground>(find.byType(CoverTintBackground))
    .palette;

/// Every answer [shownCoverProvider] gives for an album, in order.
class _Shown {
  _Shown(ProviderContainer container, String itemKey, String? auto) {
    _sub = container.listen(
      shownCoverProvider((
        item: (kind: CustomCoverKind.album, itemKey: itemKey),
        automaticCoverKey: auto,
      )),
      (_, next) => seen.add(next),
    );
  }

  late final ProviderSubscription<ShownCover> _sub;
  final seen = <ShownCover>[];

  void close() => _sub.close();
}

void main() {
  testWidgets('a custom cover replaces the source cover on an album card', (
    tester,
  ) async {
    final h = await _pump(tester);
    expect(_images<AlbumCover>(tester).where(_isCustom), isEmpty);
    await _choose(tester, h, CustomCoverKind.album, albumId('Blue', 'Zed'));
    await _untilCustom<AlbumCover>(tester, 1);
    final images = _images<AlbumCover>(tester);
    expect(images.where(_isCustom), hasLength(1));
    // Albums come newest first: Amber, Blue, Coral. Blue is the second.
    expect(_isCustom(images[1]), isTrue);
    expect(_isCustom(images[0]), isFalse);
    await unmountApp(tester);
  });

  testWidgets('removing the custom cover falls back to the source cover', (
    tester,
  ) async {
    final h = await _pump(tester);
    final id = albumId('Blue', 'Zed');
    await _choose(tester, h, CustomCoverKind.album, id);
    await _untilCustom<AlbumCover>(tester, 1);
    expect(_images<AlbumCover>(tester).where(_isCustom), hasLength(1));
    await _remove(tester, h, CustomCoverKind.album, id);
    await _untilCustom<AlbumCover>(tester, 0);
    expect(_images<AlbumCover>(tester).where(_isCustom), isEmpty);
    await unmountApp(tester);
  });

  testWidgets('a custom cover shows on an album row too', (tester) async {
    final h = await _pump(tester);
    await tester.tap(byIconButton('List'));
    await h.settle(tester, rounds: 1);
    await _choose(tester, h, CustomCoverKind.album, albumId('Coral', 'Xi'));
    await _untilCustom<AlbumCover>(tester, 1);
    expect(_images<AlbumCover>(tester).where(_isCustom), hasLength(1));
    await unmountApp(tester);
  });

  testWidgets('an artist cover is the chosen photo, round', (tester) async {
    final h = await _pump(tester, initial: '/library/artists');
    expect(_images<ArtistCover>(tester).where(_isCustom), isEmpty);
    await _choose(tester, h, CustomCoverKind.artist, _zed);
    await _untilCustom<ArtistCover>(tester, 1);
    expect(_images<ArtistCover>(tester).where(_isCustom), hasLength(1));
    final round = tester
        .widgetList<KCover>(
          find.descendant(
            of: find.byType(ArtistCover),
            matching: find.byType(KCover),
          ),
        )
        .where((k) => _isCustom(k.image));
    expect(round.single.circle, isTrue);
    await unmountApp(tester);
  });

  testWidgets('the album page header shows the custom cover', (tester) async {
    final h = await _pump(tester, initial: '/library/songs');
    final id = albumId('Blue', 'Zed');
    h.router.push(LibraryLocations.album(AlbumKey.decode(id)!));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await h.settle(tester);
    expect(_images<AlbumCover>(tester).where(_isCustom), isEmpty);
    await _choose(tester, h, CustomCoverKind.album, id);
    await _untilCustom<AlbumCover>(tester, 1);
    expect(_images<AlbumCover>(tester).where(_isCustom), hasLength(1));
    await _remove(tester, h, CustomCoverKind.album, id);
    await _untilCustom<AlbumCover>(tester, 0);
    expect(_images<AlbumCover>(tester).where(_isCustom), isEmpty);
    await unmountApp(tester);
  });

  testWidgets('the album page tint follows the cover it shows, never the '
      'other one', (tester) async {
    final h = await _pump(
      tester,
      initial: '/library/songs',
      overrides: [_distinctColors],
    );
    final id = albumId('Blue', 'Zed');
    h.router.push(LibraryLocations.album(AlbumKey.decode(id)!));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await h.settle(tester);
    final shown = _Shown(h.container, id, 'aaaaaaaaaaaaaaaa');
    expect(_tintPalette(tester), [_trackTint]);
    await _choose(tester, h, CustomCoverKind.album, id);
    await _untilTint(tester, _customTint);
    expect(_tintPalette(tester), [_customTint]);
    final storedKey = await customCoverKey(h.db, 'album', id);
    await _remove(tester, h, CustomCoverKind.album, id);
    await _untilTint(tester, _trackTint);
    expect(_tintPalette(tester), [_trackTint]);
    shown.close();
    // The picture (and so the tint key) never went through a skeleton, and
    // the custom answer carries the key stored in the database.
    expect(shown.seen.whereType<ShownCoverLoading>(), isEmpty);
    final custom = shown.seen.whereType<ShownCustomCover>().single;
    expect(custom.coverKey, storedKey);
    await unmountApp(tester);
  });

  testWidgets('a cover scrolled back within the keep-alive shows at once', (
    tester,
  ) async {
    // No tile is mounted: the providers alone, as a list that scrolled away.
    final h = await _pump(tester, initial: '/library/songs');
    final id = albumId('Blue', 'Zed');
    await _choose(tester, h, CustomCoverKind.album, id);
    // Other tiles keep the per-kind index loaded, as in a list.
    h.container.listen(
      customCoverIndexProvider(CustomCoverKind.album),
      (_, _) {},
    );
    final query = (
      item: (kind: CustomCoverKind.album, itemKey: id),
      automaticCoverKey: 'aaaaaaaaaaaaaaaa',
    );
    final first = _Shown(h.container, id, 'aaaaaaaaaaaaaaaa');
    expect(
      h.container.read(shownCoverProvider(query)),
      isNot(isA<ShownCustomCover>()),
    );
    // File reads run in real time; whichever bound trips first (real time or
    // the fake backstop) fails the test.
    await pumpUntil(
      tester,
      () => h.container.read(shownCoverProvider(query)) is ShownCustomCover,
      step: const Duration(milliseconds: 100),
      maxFake: const Duration(minutes: 30),
      what: 'the custom cover file answers',
    );
    expect(
      h.container.read(shownCoverProvider(query)),
      isA<ShownCustomCover>(),
    );
    first.close();
    // Within the keep-alive (5 s): the file answer is still loaded.
    await tester.pump(const Duration(seconds: 1));
    final again = _Shown(h.container, id, 'aaaaaaaaaaaaaaaa');
    expect(
      h.container.read(shownCoverProvider(query)),
      isA<ShownCustomCover>(),
    );
    expect(again.seen, isEmpty);
    again.close();
    await unmountApp(tester);
  });

  testWidgets('a custom cover whose file is gone tints with the track cover', (
    tester,
  ) async {
    final h = await _pump(
      tester,
      initial: '/library/songs',
      overrides: [_distinctColors],
    );
    final id = albumId('Blue', 'Zed');
    // A row whose image was never written (a restored backup).
    await setCustomCover(
      h.container.read(appDatabaseProvider),
      'album',
      id,
      'ab/${'0' * 31}9',
    );
    h.router.push(LibraryLocations.album(AlbumKey.decode(id)!));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await h.settle(tester);
    await _untilBlueAnswered(tester, h);
    expect(_images<AlbumCover>(tester).where(_isCustom), isEmpty);
    expect(_tintPalette(tester), [_trackTint]);
    await unmountApp(tester);
  });

  testWidgets('the artist page header shows the custom photo', (tester) async {
    final h = await _pump(tester, initial: '/library/songs');
    h.router.push(LibraryLocations.artist(ArtistKey('zed')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await h.settle(tester);
    await _choose(tester, h, CustomCoverKind.artist, _zed);
    await _untilCustom<ArtistCover>(tester, 1);
    expect(_images<ArtistCover>(tester).where(_isCustom), hasLength(1));
    await unmountApp(tester);
  });

  testWidgets('a grid of albums opens no file stream per tile', (tester) async {
    final built = <CustomCoverItem>[];
    final h = await _pump(
      tester,
      overrides: [
        customCoverFileProvider.overrideWith((ref, item) {
          built.add(item);
          return Stream.value(null);
        }),
      ],
    );
    expect(built, isEmpty);
    await _choose(tester, h, CustomCoverKind.album, albumId('Blue', 'Zed'));
    await pumpUntil(
      tester,
      () => built.isNotEmpty,
      what: 'the custom cover file stream opened',
    );
    // Only the one album that has a custom cover opens its file stream.
    expect(built.map((i) => i.itemKey).toSet(), {albumId('Blue', 'Zed')});
    // The three tiles share one index stream per kind.
    expect(
      h.container.read(customCoverIndexProvider(CustomCoverKind.album).exists),
      isTrue,
    );
    expect(
      h.container.read(customCoverIndexProvider(CustomCoverKind.artist).exists),
      isFalse,
    );
    await unmountApp(tester);
  });

  testWidgets('a row whose file is gone keeps the source cover', (
    tester,
  ) async {
    final h = await _pump(tester);
    // A restored backup: the row is there, the image is not.
    await setCustomCover(
      h.db,
      'album',
      albumId('Blue', 'Zed'),
      'ab/${'c' * 32}',
    );
    await h.settle(tester, rounds: 4);
    await _untilBlueAnswered(tester, h);
    expect(_images<AlbumCover>(tester).where(_isCustom), isEmpty);
    expect(find.byType(AlbumCover), findsNWidgets(3));
    await unmountApp(tester);
  });

  testWidgets('a file that is not a valid image shows the source cover', (
    tester,
  ) async {
    final h = await _pump(tester);
    final hash = 'ab/${'d' * 32}';
    final dir = h.container.read(appPathsProvider).dataDir;
    for (final size in CoverSize.values) {
      File('${dir.path}/custom_covers/${coverRelativePath(hash, size)}')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3, 4]);
    }
    final blueKey = albumId('Blue', 'Zed');
    await setCustomCover(h.db, 'album', blueKey, hash);
    final blue = find.byWidgetPredicate(
      (w) => w is AlbumCover && w.itemKey == blueKey,
    );
    final blueSource = find.descendant(
      of: blue,
      matching: find.byType(TrackCover),
    );
    final blueFile = find.descendant(of: blue, matching: find.byType(KCover));
    // The file answers in real time: wait for the result, not for rounds.
    await pumpUntil(
      tester,
      () =>
          blueFile.evaluate().isNotEmpty &&
          _isCustom(tester.widget<KCover>(blueFile).image),
      what: 'the custom file shown in Blue tile',
    );
    expect(blueFile, findsOneWidget);
    expect(_isCustom(tester.widget<KCover>(blueFile).image), isTrue);
    // The decode fails in real time: wait until the error frame shows the
    // source cover inside Blue's tile.
    await pumpUntil(
      tester,
      () => blueSource.evaluate().isNotEmpty,
      what: 'decode failure falls back',
    );
    expect(blueSource, findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('one change rebuilds only the tile it concerns', (tester) async {
    final h = await _pump(tester);
    final blue = albumId('Blue', 'Zed');
    final amber = albumId('Amber', 'Yan');
    var blueFlips = 0;
    var amberFlips = 0;
    final subs = [
      h.container.listen(
        shownCoverProvider((
          item: (kind: CustomCoverKind.album, itemKey: blue),
          automaticCoverKey: null,
        )),
        (_, _) => blueFlips++,
      ),
      h.container.listen(
        shownCoverProvider((
          item: (kind: CustomCoverKind.album, itemKey: amber),
          automaticCoverKey: null,
        )),
        (_, _) => amberFlips++,
      ),
    ];
    addTearDown(() {
      for (final s in subs) {
        s.close();
      }
    });
    await _choose(tester, h, CustomCoverKind.album, blue);
    await pumpUntil(
      tester,
      () => blueFlips > 0,
      what: 'Blue cover answer flips',
    );
    expect(blueFlips, greaterThan(0));
    expect(amberFlips, 0);
    await unmountApp(tester);
  });

  testWidgets('the index ignores writes that leave its set unchanged', (
    tester,
  ) async {
    final h = await _pump(tester);
    final index = customCoverIndexProvider(CustomCoverKind.album);
    var emissions = 0;
    final sub = h.container.listen(index, (_, _) => emissions++);
    addTearDown(sub.close);
    await h.settle(tester, rounds: 2);
    final before = emissions;
    // An artist row touches the table, but not the album set.
    await setCustomCover(h.db, 'artist', _zed, 'd' * 64);
    await h.settle(tester, rounds: 4);
    expect(emissions, before);
    await unmountApp(tester);
  });
}
