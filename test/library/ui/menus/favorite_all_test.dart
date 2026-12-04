import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/browse_items.dart';
import 'package:kanaru/src/library/domain/browse/menu_targets.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_ids.dart';
import 'package:kanaru/src/library/ui/menus/album_menu.dart';
import 'package:kanaru/src/library/ui/menus/artist_menu.dart';
import 'package:kanaru/src/library/ui/menus/favorite_all.dart';
import 'package:kanaru/src/library/ui/menus/group_menu.dart';
import 'package:kanaru/src/library/ui/menus/menu_model.dart';
import 'package:kanaru/src/library/ui/menus/menu_origin.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import 'package:material_ui/material_ui.dart' show SnackBar;

import '../playlists/support/playlist_ui_harness.dart';
import 'menu_fixtures.dart';

typedef _Build = MenuSpec Function(List<TrackId> ids);

final _builders = <String, _Build>{
  'album': (ids) => buildAlbumMenu(
    AlbumMenuData(
      album: albumSummary('Blue', 'Miles', tracks: ids.length),
      key: albumKeyOf('Blue', 'Miles'),
      ids: ids,
      folders: [folderRef('Dir')],
    ),
    const MenuOrigin.list(),
    env(),
  ),
  'artist': (ids) => buildArtistMenu(
    ArtistMenuData(
      artist: ArtistSummary(
        key: 'k',
        name: 'Vu',
        trackCount: ids.length,
        albumCount: 1,
        durationMs: 1000,
        coverKey: null,
      ),
      key: ArtistKey(groupKey('Vu')),
      albums: ArtistAlbums(own: [albumSummary('Own', 'Vu')], appears: const []),
      ids: ids,
      folders: [folderRef('A')],
    ),
    const MenuOrigin.list(),
    env(),
  ),
  'genre': (ids) => _group(GroupMenuKind.genre, ids),
  'language': (ids) => _group(GroupMenuKind.language, ids),
};

MenuSpec _group(GroupMenuKind kind, List<TrackId> ids) => buildGroupMenu(
  GroupMenuData(
    kind: kind,
    key: 'k',
    name: 'Name',
    ids: ids,
    albums: [albumSummary('A', 'X')],
    folders: [folderRef('One')],
    durationMs: 1000,
  ),
  const MenuOrigin.list(),
  env(),
);

Future<void> _toast(WidgetTester t, String text) => pumpLiveUntil(
  t,
  () => find.text(text).evaluate().isNotEmpty,
  what: 'toast "$text"',
);

Future<void> _run(PlaylistUiHarness h, WidgetTester t, MenuSpec spec) {
  final action = rowOf(spec, MenuItemId.favorite).action;
  return h.launch(t, (c) => (action as RunAction).run(c));
}

void main() {
  for (final entry in _builders.entries) {
    uiTest('${entry.key} menu: says how many were added and already there', (
      t,
    ) async {
      final h = await PlaylistUiHarness.pump(t);
      final tracks = (await t.runAsync(() => h.fixture.tracks(3)))!;
      await t.runAsync(
        () => h.fixture.repo.addToPlaylists(
          tracks: [tracks.first],
          playlistUids: [PlaylistUids.favorites],
        ),
      );
      unawaited(_run(h, t, entry.value(tracks)));
      await _toast(t, h.l10n(t).playlistFavoritedAll(2, 1));
      expect(
        await t.runAsync(() => h.fixture.liveTracks(PlaylistUids.favorites)),
        hasLength(3),
      );
    });
  }

  uiTest('a duplicate-hidden song is written but not counted', (t) async {
    final h = await PlaylistUiHarness.pump(t);
    final tracks = (await t.runAsync(() => h.fixture.tracks(3)))!;
    await t.runAsync(
      () => h.fixture.db.customStatement(
        'UPDATE tracks SET dup_hidden = 1 WHERE id = ${tracks.last.value}',
      ),
    );
    unawaited(_run(h, t, _builders['album']!(tracks)));
    await _toast(t, h.l10n(t).playlistFavoritedAll(2, 0));
    expect(
      await t.runAsync(() => h.fixture.liveTracks(PlaylistUids.favorites)),
      hasLength(3),
    );
  });

  uiTest('a failing write says libraryFavoriteFailed', (t) async {
    final h = await PlaylistUiHarness.pump(t);
    unawaited(
      h.launch(
        t,
        (c) =>
            addAllToFavoritesAndSay(c, (_, _) async => throw StateError('x')),
      ),
    );
    await _toast(t, h.l10n(t).libraryFavoriteFailed);
  });

  uiTest('a source that already said why adds no toast', (t) async {
    final h = await PlaylistUiHarness.pump(t);
    await h.launch(t, (c) => addAllToFavoritesAndSay(c, (_, _) async => null));
    await t.pump();
    expect(find.text(h.l10n(t).libraryFavoriteFailed), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
