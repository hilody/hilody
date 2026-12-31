import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/online_song_menu_spec.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;

import '../../../database/support/test_db.dart';
import '../../browse/support/library_fixture.dart';
import 'menu_fixtures.dart';

class _Ask extends Fake implements AskAiEntry {}

MenuSpec _menu({
  MenuOrigin origin = const MenuOrigin.list(),
  List<String> artists = const ['Miles'],
  List<String> albumArtists = const [],
  String? album = 'Blue',
  String? folder = 'Blue',
  bool favorite = false,
  bool selected = false,
  bool canReveal = true,
  bool trash = false,
  String? lyricsLabel,
  Future<bool> Function(BuildContext)? openLyrics,
}) => buildSongMenu(
  SongMenuData(
    info: trackInfo(artists: artists, album: album),
    links: trackLinks(
      artists: artists,
      albumArtists: albumArtists,
      album: album,
      folder: folder,
    ),
    favorite: favorite,
    selected: selected,
    lyricsLabel: lyricsLabel,
    openLyrics: openLyrics,
  ),
  origin,
  env(canReveal: canReveal, trash: trash),
);

List<MenuItemSpec> _goItems(MenuSpec spec) {
  final page = spec.pages[goToPageKey];
  if (page != null) return page.groups.expand((g) => g).toList();
  return [
    for (final g in spec.groups)
      for (final i in g)
        if (i.id == MenuItemId.goTo) i,
  ];
}

void main() {
  test(
    'a pathless song keeps its album link and omits the folder destination',
    () {
      final menu = _menu(folder: null);
      final ids = _goItems(menu).map((i) => i.id).toList();
      expect(ids, isNot(contains(MenuItemId.goFolder)));
      expect(ids, contains(MenuItemId.goAlbum));
    },
  );

  test('a song menu has no cover button', () {
    expect(_menu().header.action, isNull);
  });

  test('action bar add to playlist takes the song and its title', () {
    expect(
      _menu().actionBar!.playlistAction,
      MenuAction.addToPlaylist(
        AddToPlaylistRequest(tracks: [TrackId(1)], sourceLabel: 'So What'),
      ),
    );
  });

  test('on a playlist page the add picker leaves that playlist out', () {
    expect(
      _menu(origin: const MenuOrigin.playlist('p1')).actionBar!.playlistAction,
      MenuAction.addToPlaylist(
        AddToPlaylistRequest(
          tracks: [TrackId(1)],
          sourceLabel: 'So What',
          excludePlaylistUid: 'p1',
        ),
      ),
    );
    for (final origin in [
      const MenuOrigin.list(),
      const MenuOrigin.own(),
      const MenuOrigin.genre('indie'),
    ]) {
      final action = _menu(origin: origin).actionBar!.playlistAction;
      expect(
        (action as AddToPlaylistAction).request.excludePlaylistUid,
        isNull,
        reason: '$origin',
      );
    }
  });

  test(
    'rows of a song in a list follow canonical order with sticky action bar',
    () {
      final spec = _menu(openLyrics: (_) async => false);
      expect(rowIds(spec.groups), [
        MenuItemId.lyrics,
        MenuItemId.select,
        MenuItemId.goTo,
        MenuItemId.edit,
      ]);
      expect(spec.groups.expand((g) => g).every((r) => !r.soon), isTrue);
      expect(rowIds(spec.advanced), [MenuItemId.copy, MenuItemId.hide]);
      expect(spec.actionBar!.queueIds, [TrackId(1)]);
      expect(spec.actionBar, isNotNull);
      expect(spec.actionBar!.kind, MenuBarKind.song);
      expect(spec.header.title, 'So What');
      expect(spec.header.subtitle, 'Miles');
      expect(spec.header.note, '3:00');
    },
  );

  test('a five-row song uses three tiles without Advanced', () {
    final spec = _menu();
    expect(spec.tiles, [
      MenuItemId.playNext,
      MenuItemId.queueAppend,
      MenuItemId.playlist,
    ]);
    expect(rowIds(spec.groups), [
      MenuItemId.select,
      MenuItemId.goTo,
      MenuItemId.copy,
      MenuItemId.edit,
      MenuItemId.hide,
    ]);
    expect(spec.advanced, isEmpty);
    expect(spec.actionBar!.favoriteIds, [TrackId(1)]);
  });

  test('a remote song keeps only the actions that work for it', () {
    final base = trackInfo();
    final spec = buildSongMenu(
      SongMenuData(
        info: TrackInfo(
          id: base.id,
          title: base.title,
          status: TrackAvailability.remote,
          relPath: 'yt-1',
          artist: 'Miles',
        ),
        links: trackLinks(artists: const [], album: null, folder: ''),
        favorite: true,
        selected: false,
        openLyrics: (_) async => false,
      ),
      const MenuOrigin.list(),
      env(),
    );
    expect(rowIds(spec.groups), [
      MenuItemId.library,
      MenuItemId.lyrics,
      MenuItemId.select,
      MenuItemId.copy,
    ]);
    expect(spec.advanced, isEmpty);
    expect(spec.actionBar!.queueIds, [TrackId(1)]);
    expect(spec.actionBar, isNotNull);
    expect(spec.favoriteClosesWhenOn, isTrue);
  });

  test(
    'a WebDAV present song enables hide and is excluded as a local row',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      final dav = await addSource(
        db,
        kind: SourceKind.webdav,
        uid: 'dav-1',
        name: 'NAS',
      );
      final id = TrackId(
        await addLibraryTrack(
          db,
          source: dav,
          locator: 'Music/song.flac',
          title: 'Ocean Eyes',
          artists: ['Billie Eilish'],
          album: 'dont smile at me',
        ),
      );
      final spec = buildSongMenu(
        SongMenuData(
          info: TrackInfo(
            id: id,
            title: 'Ocean Eyes',
            status: TrackAvailability.present,
            relPath: 'Music/song.flac',
            artists: const ['Billie Eilish'],
            album: 'dont smile at me',
            durationMs: 378000,
            cloudSourceUid: 'dav-1',
            cloudSourceKind: SourceKind.webdav,
          ),
          links: trackLinks(
            artists: const ['Billie Eilish'],
            album: 'dont smile at me',
            folder: 'Music',
            sourceName: 'NAS',
          ),
          favorite: false,
          selected: false,
          openLyrics: (_) async => false,
          keep: const [
            MenuItemSpec(
              MenuItemId.keepOffline,
              icon: KIcons.lyrics,
              title: 'Keep',
            ),
          ],
        ),
        const MenuOrigin.list(),
        MenuEnv(
          l10n: l10n,
          canReveal: true,
          pathOf: env().pathOf,
          askAi: _Ask(),
        ),
      );
      expect(rowIds(spec.groups), [
        MenuItemId.keepOffline,
        MenuItemId.lyrics,
        MenuItemId.select,
        MenuItemId.goTo,
        MenuItemId.edit,
      ]);
      expect(rowIds(spec.advanced), [
        MenuItemId.ai,
        MenuItemId.copy,
        MenuItemId.hide,
      ]);
      expect(spec.header.note, '6:18 · NAS');
      expect(spec.header.noteDanger, isFalse);
      expect(rowOf(spec, MenuItemId.hide).active, isTrue);
      expect(rowOf(spec, MenuItemId.hide).enabled, isTrue);

      final exclusion = await MembershipRepository(db).exclude([id], 5000);
      expect(exclusion.ids, {id});
    },
  );

  test(
    'a synced WebDAV song reflects cloud account states on header line 3',
    () {
      for (final (availability, expectedNote, expectedDanger) in [
        (CloudAvailability.gone, '6:18 · No longer on Rclone', true),
        (CloudAvailability.needsLogin, '6:18 · Sign in again · Rclone', true),
        (CloudAvailability.unreachable, '6:18 · Can’t connect · Rclone', false),
        (CloudAvailability.offline, '6:18 · Network required · Rclone', false),
        (CloudAvailability.removed, '6:18 · Account deleted · Rclone', false),
      ]) {
        final spec = buildSongMenu(
          SongMenuData(
            info: TrackInfo(
              id: TrackId(7),
              title: 'Moon (m4a)',
              status: TrackAvailability.present,
              relPath: 'Music/moon.m4a',
              artists: const ['Fixture'],
              durationMs: 378000,
              cloudSourceUid: 'dav-1',
              cloudSourceKind: SourceKind.webdav,
              cloudGone: availability == CloudAvailability.gone,
            ),
            links: trackLinks(
              artists: const ['Fixture'],
              album: 'Alb',
              folder: 'Music',
              sourceName: 'Rclone',
            ),
            favorite: false,
            selected: false,
            cloud: (
              uid: 'dav-1',
              kind: SourceKind.webdav,
              name: 'Rclone',
              availability: availability,
              block: null,
              refreshesSongs: false,
            ),
          ),
          const MenuOrigin.list(),
          env(),
        );
        expect(spec.header.note, expectedNote, reason: availability.name);
        expect(
          spec.header.noteDanger,
          expectedDanger,
          reason: availability.name,
        );
      }
    },
  );

  test(
    'a cloud remote song in library has Advanced with Remove from library',
    () {
      final spec = buildSongMenu(
        SongMenuData(
          info: TrackInfo(
            id: TrackId(9),
            title: 'Bellyache',
            status: TrackAvailability.remote,
            relPath: 'sub-9',
            artist: 'Billie Eilish',
            cloudSourceUid: 'sub-1',
            cloudSourceKind: SourceKind.subsonic,
          ),
          links: trackLinks(
            artists: const ['Billie Eilish'],
            album: null,
            folder: '',
            sourceName: 'Navidrome',
          ),
          favorite: false,
          selected: false,
          inLibrary: true,
          openLyrics: (_) async => false,
        ),
        const MenuOrigin.list(),
        env(),
      );
      expect(rowIds(spec.groups), [
        MenuItemId.lyrics,
        MenuItemId.select,
        MenuItemId.goTo,
        MenuItemId.edit,
      ]);
      expect(rowIds(spec.advanced), [
        MenuItemId.copy,
        MenuItemId.libraryRemove,
      ]);
      expect(
        rowOf(spec, MenuItemId.libraryRemove).title,
        'Remove from library',
      );
      expect(rowIds(spec.groups), isNot(contains(MenuItemId.libraryRemove)));
    },
  );

  group('remote song head', () {
    MenuHeader head({
      RemoteTrackInfo? remote,
      int? durationMs = 200000,
      bool pluginGone = false,
    }) => buildSongMenu(
      SongMenuData(
        info: TrackInfo(
          id: TrackId(1),
          title: 'Blinding Lights',
          status: TrackAvailability.remote,
          relPath: 'x',
          artist: 'The Weeknd',
          album: 'After Hours',
          durationMs: durationMs,
          remote: remote,
        ),
        links: trackLinks(
          artists: const [],
          album: null,
          folder: '',
          sourceName: 'Audius',
        ),
        favorite: false,
        selected: false,
        online: OnlineMenuFacts(
          state: pluginGone
              ? TrackSourceState.removed
              : TrackSourceState.available,
          sourceName: 'Audius',
          openLink: (_, _) async {},
        ),
      ),
      const MenuOrigin.list(),
      env(),
    ).header;

    const live = RemoteTrackInfo(
      sourceId: 2,
      installId: 'audius',
      locator: 'x',
    );

    test('shows artist on line 2 and "m:ss · source" on line 3', () {
      final h = head(remote: live);
      expect(h.subtitle, 'The Weeknd');
      expect(h.note, '3:20 · Audius');
      expect(h.noteDanger, isFalse);
    });

    test(
      'a removed plugin says so, keeps duration first, and marks noteDanger',
      () {
        final h = head(pluginGone: true);
        expect(h.note, '3:20 · Plugin removed · Audius');
        expect(h.subtitle, 'The Weeknd');
        expect(h.noteDanger, isTrue);
      },
    );
  });

  test('the lyrics source row lives in Group 3 when active', () {
    Future<bool> open(BuildContext _) async => false;
    final spec = _menu(lyricsLabel: 'Lyrics in tag · Synced', openLyrics: open);
    expect(spec.groups.first.map((i) => i.id), [
      MenuItemId.lyrics,
      MenuItemId.select,
    ]);
    final row = rowOf(spec, MenuItemId.lyrics);
    expect(row.title, 'Lyrics source');
    expect(row.subtitle, 'Lyrics in tag · Synced');
    expect(row.action, isA<RunOverAction>());
    expect(row.soon, isFalse);
    expect(row.active, isTrue);
  });

  test('without a lyrics module the lyrics placeholder is omitted', () {
    final spec = _menu();
    expect(rowIds(spec.groups), isNot(contains(MenuItemId.lyrics)));
    expect(hasRow(spec, MenuItemId.lyrics), isFalse);
    expect(spec.advanced, isEmpty);
  });

  test('on a playlist page removal comes first', () {
    final spec = withSongPageRows(
      _menu(openLyrics: (_) async => false),
      l10n: l10n,
      playlistGroup: [
        const MenuItemSpec(
          MenuItemId.playlistRemove,
          icon: KIcons.playlistRemove,
          title: 'Remove',
        ),
      ],
    );
    expect(rowIds(spec.groups), [
      MenuItemId.playlistRemove,
      MenuItemId.lyrics,
      MenuItemId.select,
      MenuItemId.goTo,
    ]);
    expect(rowIds(spec.advanced), [
      MenuItemId.copy,
      MenuItemId.edit,
      MenuItemId.hide,
    ]);
  });

  test('unimplemented actions are absent at both levels', () {
    final spec = _menu();
    expect(rowOf(spec, MenuItemId.edit).active, isTrue);
    expect(rowOf(spec, MenuItemId.edit).action, isA<RunAction>());
    expect(rowIds(spec.groups), contains(MenuItemId.edit));
    expect(hasRow(spec, MenuItemId.delete), isFalse);
    expect(hasRow(spec, MenuItemId.ai), isFalse);
    expect(spec.advanced, isEmpty);
    expect(rowOf(spec, MenuItemId.hide).soon, isFalse);
    expect(rowOf(spec, MenuItemId.hide).active, isTrue);
    expect(rowOf(spec, MenuItemId.hide).action, isA<RunAction>());
  });

  test('a song whose file is gone dims "Edit song info" with the reason', () {
    final spec = buildSongMenu(
      SongMenuData(
        info: trackInfo(status: TrackAvailability.missing),
        links: trackLinks(),
        favorite: false,
        selected: false,
      ),
      const MenuOrigin.list(),
      env(),
    );
    final row = rowOf(spec, MenuItemId.edit);
    expect(row.enabled, isFalse);
    expect(row.subtitle, 'File not found');
  });

  test(
    'neither trash nor permanent deletion is offered before implementation',
    () {
      for (final trash in [true, false]) {
        expect(hasRow(_menu(trash: trash), MenuItemId.delete), isFalse);
      }
    },
  );

  test('favorite and select flip with state in header and body', () {
    final onBody = _menu(favorite: true, selected: true);
    expect(onBody.actionBar!.favoriteOn, isTrue);
    expect(onBody.actionBar!.favoriteIds, [TrackId(1)]);
    expect(hasRow(onBody, MenuItemId.favorite), isFalse);
    expect(rowOf(onBody, MenuItemId.select).icon, KIcons.deselect);
    expect(
      rowOf(onBody, MenuItemId.select).action,
      MenuAction.select(TrackId(1), on: false),
    );
    expect(rowOf(onBody, MenuItemId.select).title, 'Deselect');
  });

  test('no album, artist, or folder: dimmed "No album" when sole missing destination', () {
    final row = rowOf(
      _menu(album: null, artists: const [], folder: null),
      MenuItemId.goTo,
    );
    expect(row.enabled, isFalse);
    expect(row.title, 'Go to album');
    expect(row.subtitle, 'No album');
  });

  test('no album with valid artist: missing album is dropped from Go to', () {
    final spec = _menu(album: null, artists: const ['Miles'], folder: null);
    final row = rowOf(spec, MenuItemId.goTo);
    expect(row.enabled, isTrue);
    expect(row.title, 'Go to artist');
    expect(row.subtitle, 'Miles');
    expect(hasRow(spec, MenuItemId.goAlbum), isFalse);
  });

  test(
    '4 artists open Go to sub-page with 4 separate artist rows and no chips',
    () {
      final four = _menu(
        album: null,
        folder: null,
        artists: const ['A', 'B', 'C', 'D'],
      );
      final goRow = rowOf(four, MenuItemId.goTo);
      expect(goRow.page, goToPageKey);
      expect(goRow.chips, isEmpty);
      expect(goRow.subtitle, '4 artists');
      final page = four.pages[goToPageKey]!;
      expect(page.groups.single.map((r) => r.title), ['A', 'B', 'C', 'D']);
      expect(
        page.groups.single.every(
          (r) => r.subtitle == 'Artist' && r.chips.isEmpty,
        ),
        isTrue,
      );
    },
  );

  test('album artist appears in Go to only when not among song artists', () {
    expect(
      _goItems(_menu()).any((r) => r.id == MenuItemId.goAlbumArtist),
      isFalse,
    );
    final spec = _menu(albumArtists: ['Various']);
    final aa = _goItems(spec)
        .singleWhere((r) => r.id == MenuItemId.goAlbumArtist);
    expect(aa.title, 'Various');
    expect(aa.subtitle, 'Album artist');
    expect(aa.action, isA<GoAction>());
  });

  group('origin', () {
    test('album page omits album from Go to', () {
      final spec = _menu(origin: MenuOrigin.album(albumKeyOf('Blue', 'Miles')));
      expect(_goItems(spec).any((r) => r.id == MenuItemId.goAlbum), isFalse);
      expect(_goItems(spec).any((r) => r.id == MenuItemId.goArtist), isTrue);
    });

    test('another album page keeps the album destination', () {
      final spec = _menu(
        origin: MenuOrigin.album(albumKeyOf('Other', 'Miles')),
      );
      expect(_goItems(spec).any((r) => r.id == MenuItemId.goAlbum), isTrue);
    });

    test('folder page omits folder from Go to and puts reveal in Advanced', () {
      final spec = _menu(origin: const MenuOrigin.folder(1, 'Blue'));
      expect(_goItems(spec).any((r) => r.id == MenuItemId.goFolder), isFalse);
      final row = rowOf(spec, MenuItemId.reveal);
      expect(row.action, const MenuAction.reveal('/home/u/Music/Blue/1.flac'));
      expect(row.active, isTrue);
      expect(rowIds(spec.advanced), [
        MenuItemId.copy,
        MenuItemId.reveal,
        MenuItemId.hide,
      ]);
    });

    test('folder page above the song folder keeps folder in Go to', () {
      final spec = _menu(origin: const MenuOrigin.folder(1, ''));
      expect(_goItems(spec).any((r) => r.id == MenuItemId.goFolder), isTrue);
      expect(hasRow(spec, MenuItemId.reveal), isFalse);
    });

    test(
      'reveal in Advanced is omitted where the file manager is unavailable',
      () {
        final spec = _menu(
          origin: const MenuOrigin.folder(1, 'Blue'),
          canReveal: false,
        );
        expect(hasRow(spec, MenuItemId.reveal), isFalse);
      },
    );

    test(
      'artist page omits that artist from Go to while keeping co-artists',
      () {
        final page = MenuOrigin.artist(ArtistKey(groupKey('Miles')));
        final solo = _menu(origin: page, artists: ['Miles']);
        expect(_goItems(solo).any((r) => r.id == MenuItemId.goArtist), isFalse);
        final duo = _menu(origin: page, artists: ['Miles', 'Coltrane']);
        expect(
          _goItems(duo)
              .where((r) => r.id == MenuItemId.goArtist)
              .map((r) => r.title),
          ['Coltrane'],
        );
      },
    );

    test('artist page omits that artist from album artists too', () {
      final page = MenuOrigin.artist(ArtistKey(groupKey('Various')));
      final spec = _menu(origin: page, albumArtists: ['Various']);
      expect(
        _goItems(spec).any((r) => r.id == MenuItemId.goAlbumArtist),
        isFalse,
      );
    });

    test('a menu never links to the page it was opened from', () {
      final blue = albumKeyOf('Blue', 'Miles');
      final miles = ArtistKey(groupKey('Miles'));
      final cases = <MenuOrigin, String>{
        MenuOrigin.album(blue): LibraryLocations.album(blue),
        MenuOrigin.artist(miles): LibraryLocations.artist(miles),
      };
      cases.forEach((origin, self) {
        final spec = _menu(
          origin: origin,
          artists: ['Miles', 'Coltrane'],
          albumArtists: ['Miles'],
        );
        expect(goLocations(spec), isNot(contains(self)), reason: '$origin');
      });
    });
  });
}
