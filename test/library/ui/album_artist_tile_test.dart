import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/browse/custom_cover_index_providers.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/library/ui/browse/item_covers.dart';
import 'package:hilody/src/library/ui/collections/album_tile.dart';
import 'package:hilody/src/library/ui/collections/artist_tile.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/remote_covers.dart';
import 'package:hilody/src/media/domain/track_art.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../database/support/test_db.dart';
import '../../support/icon_button_finders.dart';
import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

const _remote = RemoteCoverRef(
  installId: 'plugin',
  kind: RemoteCoverKind.track,
  itemId: 'lights',
  url: 'https://example.org/cover',
);
final _album = AlbumKey('the weeknd', 'after hours');
final _artist = ArtistKey('the weeknd');

Future<LibraryHarness> _pump(
  WidgetTester tester, {
  required bool album,
  bool mixed = false,
  File? custom,
  String? owner,
}) async {
  final h = await pumpLibrary(
    tester,
    initial: album ? '/library/albums' : '/library/artists',
    overrides: [
      if (custom != null) ...[
        customCoverIndexProvider(CustomCoverKind.album)
            .overrideWith((ref) => Stream.value({_album.encode()})),
        customCoverFileProvider((
          kind: CustomCoverKind.album,
          itemKey: _album.encode(),
        )).overrideWith((ref) => Stream.value(custom)),
      ],
    ],
  );
  final plugin = await addSource(h.db, kind: 'plugin', root: 'plugin');
  final id = await addLibraryTrack(
    h.db,
    source: plugin,
    locator: 'lights',
    albumArtist: owner,
    artists: ['The Weeknd'],
    album: 'After Hours',
  );
  await h.db.customUpdate(
    "UPDATE tracks SET status = 'remote', in_library = 1, cover_url = ? WHERE id = ?",
    variables: [Variable.withString(_remote.url!), Variable.withInt(id)],
    updates: {h.db.tracks},
  );
  if (mixed) {
    await addLibraryTrack(
      h.db,
      source: h.sourceId,
      locator: 'local',
      artists: ['The Weeknd'],
      album: 'After Hours',
      coverKey: 'local-key',
    );
  }
  await h.settle(tester);
  return h;
}

TrackArt _art(WidgetTester tester, Type parent) => tester
    .widget<TrackCover>(
      find.descendant(
        of: find.byType(parent),
        matching: find.byType(TrackCover),
      ),
    )
    .art;

void main() {
  for (final album in [true, false]) {
    final label = album ? 'album' : 'artist';
    for (final mixed in [false, true]) {
      final source = mixed ? 'local key' : 'plugin track';
      testWidgets('$label grid, row and header use the $source', (
        tester,
      ) async {
        final h = await _pump(tester, album: album, mixed: mixed);
        final seed = album ? _album.encode() : 'The Weeknd';
        final expected = mixed
            ? TrackArt.local(coverKey: 'local-key', seed: seed)
            : TrackArt.remote(_remote, seed: seed);
        expect(_art(tester, album ? AlbumCard : ArtistTile), expected);
        await tester.tap(byIconButton(album ? 'List' : 'Grid'));
        await h.settle(tester);
        expect(_art(tester, album ? AlbumTile : ArtistCard), expected);
        h.router.push(
          album
              ? LibraryLocations.album(_album)
              : LibraryLocations.artist(_artist),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await h.settle(tester);
        expect(_art(tester, album ? AlbumCover : ArtistCover), expected);
        await unmountApp(tester);
      });
    }
  }

  testWidgets('an album-only artist gets the remote photo from owned albums', (
    tester,
  ) async {
    final h = await _pump(tester, album: false, owner: 'Max Martin');
    h.router.push(LibraryLocations.artist(ArtistKey('max martin')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await h.settle(tester);
    expect(
      _art(tester, ArtistCover),
      TrackArt.remote(_remote, seed: 'Max Martin'),
    );
    await unmountApp(tester);
  });

  testWidgets(
    'album-only header uses the newest year, title key and first track id',
    (tester) async {
      final h = await _pump(tester, album: false, owner: 'Max Martin');
      final plugin = await addSource(h.db, kind: 'plugin', root: 'second');
      for (final (album, locator, year) in [
        ('Alpha', 'old', 2020),
        ('Zulu', 'other', 2024),
        ('Moon', 'winner', 2024),
        ('Moon', 'another', 2024),
      ]) {
        final id = await addLibraryTrack(
          h.db,
          source: plugin,
          locator: locator,
          albumArtist: 'Max Martin',
          artists: ['The Weeknd'],
          album: album,
          year: year,
        );
        await h.db.customUpdate(
          "UPDATE tracks SET status = 'remote', in_library = 1, cover_url = ? WHERE id = ?",
          variables: [
            Variable.withString('https://example.org/$locator'),
            Variable.withInt(id),
          ],
          updates: {h.db.tracks},
        );
      }
      await h.settle(tester);
      h.router.push(LibraryLocations.artist(ArtistKey('max martin')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle(tester);
      expect(_art(tester, ArtistCover).remote?.itemId, 'winner');
      await unmountApp(tester);
    },
  );

  testWidgets('a custom album cover takes precedence over the plugin track', (
    tester,
  ) async {
    final file = File('/covers/full/ab/abababababababababababababababab.jpg');
    await _pump(tester, album: true, custom: file);
    // The outermost one: a thumb that fails to load builds the full file too.
    final cover = tester.widget<KCover>(
      find
          .descendant(
            of: find.byType(AlbumCard),
            matching: find.byWidgetPredicate(
              (w) => w is KCover && w.image is FileImage,
            ),
          )
          .first,
    );
    // A card this small reads the thumb; the full file, then the plugin
    // cover, stand behind it.
    final thumb = File('/covers/thumb/ab/abababababababababababababababab.jpg');
    expect(cover.image, FileImage(thumb));
    final full = cover.errorFallback as KCover;
    expect(full.image, FileImage(file));
    expect((full.errorFallback as TrackCover).art.remote, _remote);
    await unmountApp(tester);
  });
}
