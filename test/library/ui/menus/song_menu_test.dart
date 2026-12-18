import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/online_song_menu_spec.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;

import '../../../database/support/test_db.dart';
import '../../browse/support/library_fixture.dart';
import 'menu_fixtures.dart';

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
  Future<void> Function(BuildContext)? openLyrics,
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

void main() {
  test('a pathless song keeps its album link and omits the folder action', () {
    final menu = _menu(folder: null);
    expect(hasRow(menu, MenuItemId.goFolder), isFalse);
    expect(hasRow(menu, MenuItemId.goAlbum), isTrue);
  });
  test('a song menu has no cover button', () {
    expect(_menu().header.action, isNull);
  });

  test('add to playlist takes the song and its title', () {
    expect(
      rowOf(_menu(), MenuItemId.playlist).action,
      MenuAction.addToPlaylist(
        AddToPlaylistRequest(tracks: [TrackId(1)], sourceLabel: 'So What'),
      ),
    );
  });

  test('on a playlist page the add picker leaves that playlist out', () {
    expect(
      rowOf(
        _menu(origin: const MenuOrigin.playlist('p1')),
        MenuItemId.playlist,
      ).action,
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
      final action = rowOf(_menu(origin: origin), MenuItemId.playlist).action;
      expect(
        (action as AddToPlaylistAction).request.excludePlaylistUid,
        isNull,
        reason: '$origin',
      );
    }
  });

  test('rows of a song in a list, and the queue ids captured', () {
    final spec = _menu();
    expect(rowIds(spec.groups), [
      MenuItemId.goAlbum,
      MenuItemId.goArtist,
      MenuItemId.goFolder,
      MenuItemId.lyrics,
      MenuItemId.playlist,
      MenuItemId.favorite,
      MenuItemId.edit,
      MenuItemId.select,
      MenuItemId.ai,
      MenuItemId.advanced,
    ]);
    expect(rowIds(spec.advanced), [MenuItemId.hide, MenuItemId.delete]);
    expect(spec.queueIds, [TrackId(1)]);
    expect(spec.header.title, 'So What');
    expect(spec.header.subtitle, 'Miles · Blue');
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
          // No `remote`: the plugin source may be gone; the status decides.
        ),
        links: trackLinks(artists: const [], album: null, folder: ''),
        favorite: true,
        selected: false,
      ),
      const MenuOrigin.list(),
      env(),
    );
    expect(rowIds(spec.groups), [
      MenuItemId.lyrics,
      MenuItemId.playlist,
      MenuItemId.favorite,
      MenuItemId.library,
      MenuItemId.select,
    ]);
    expect(spec.advanced.expand((g) => g), isEmpty);
    expect(spec.queueIds, [TrackId(1)]);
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
        ),
        const MenuOrigin.list(),
        env(),
      );
      expect(rowOf(spec, MenuItemId.hide).active, isTrue);
      expect(rowOf(spec, MenuItemId.hide).enabled, isTrue);

      final exclusion = await MembershipRepository(db).exclude([id], 5000);
      expect(exclusion.ids, {id});
    },
  );

  test('a cloud remote song has no Advanced sub-menu', () {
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
      ),
      const MenuOrigin.list(),
      env(),
    );
    expect(spec.advanced.expand((g) => g), isEmpty);
    expect(hasRow(spec, MenuItemId.advanced), isFalse);
    expect(hasRow(spec, MenuItemId.library), isTrue);
  });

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
          copyLink: (_, _) async {},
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

    test('shows the artist and a source line, not the album', () {
      final h = head(remote: live);
      expect(h.subtitle, 'The Weeknd');
      expect(h.note, 'Audius · 3:20');
    });

    test('a removed plugin says so and keeps the source name', () {
      expect(head(pluginGone: true).note, 'Plugin removed · Audius');
      expect(head(pluginGone: true).subtitle, 'The Weeknd');
    });
  });

  test('the lyrics source row is a group of its own after Go to', () {
    Future<void> open(BuildContext _) async {}
    final spec = _menu(lyricsLabel: 'Lyrics in tag · Synced', openLyrics: open);
    expect(spec.groups[1].map((i) => i.id), [MenuItemId.lyrics]);
    final row = rowOf(spec, MenuItemId.lyrics);
    expect(row.title, 'Lyrics source');
    expect(row.subtitle, 'Lyrics in tag · Synced');
    expect(row.soon, isFalse);
    expect(row.active, isTrue);
    expect(spec.advanced.expand((g) => g).map((i) => i.id), [
      MenuItemId.hide,
      MenuItemId.delete,
    ]);
  });

  test('without a lyrics module the row is a soon row at the same place', () {
    final spec = _menu();
    expect(spec.groups[1].map((i) => i.id), [MenuItemId.lyrics]);
    expect(rowOf(spec, MenuItemId.lyrics).soon, isTrue);
    expect(rowOf(spec, MenuItemId.lyrics).active, isFalse);
  });

  test('on a playlist page the playlist rows come before the lyrics row', () {
    final spec = withSongPageRows(
      _menu(openLyrics: (_) async {}),
      playlistGroup: [
        const MenuItemSpec(
          MenuItemId.playlistRemove,
          icon: KIcons.delete,
          title: 'Remove',
        ),
      ],
    );
    expect(rowIds(spec.groups).take(6), [
      MenuItemId.goAlbum,
      MenuItemId.goArtist,
      MenuItemId.goFolder,
      MenuItemId.playlistRemove,
      MenuItemId.lyrics,
      MenuItemId.playlist,
    ]);
  });

  test('rows that are not built are dimmed with the coming-soon label', () {
    final spec = _menu();
    for (final id in [MenuItemId.edit, MenuItemId.ai, MenuItemId.delete]) {
      expect(rowOf(spec, id).soon, isTrue, reason: '$id');
      expect(rowOf(spec, id).active, isFalse);
    }
    expect(rowOf(spec, MenuItemId.ai).pro, isFalse);
    expect(rowOf(spec, MenuItemId.delete).danger, isTrue);
    expect(rowOf(spec, MenuItemId.hide).soon, isFalse);
    expect(rowOf(spec, MenuItemId.hide).active, isTrue);
    expect(rowOf(spec, MenuItemId.hide).action, isA<RunAction>());
    expect(rowOf(spec, MenuItemId.playlist).soon, isFalse);
    expect(rowOf(spec, MenuItemId.playlist).active, isTrue);
    expect(rowOf(spec, MenuItemId.favorite).active, isTrue);
    expect(rowOf(spec, MenuItemId.select).active, isTrue);
  });

  test('the delete row says Trash on desktop', () {
    expect(rowOf(_menu(), MenuItemId.delete).title, 'Delete files from device');
    expect(
      rowOf(_menu(trash: true), MenuItemId.delete).title,
      'Move files to Trash',
    );
  });

  test('favorite and select rows flip with the state', () {
    final on = _menu(favorite: true, selected: true);
    expect(
      rowOf(on, MenuItemId.favorite).action,
      MenuAction.favorite([TrackId(1)], on: false),
    );
    expect(rowOf(on, MenuItemId.favorite).title, 'Remove from favorites');
    expect(
      rowOf(on, MenuItemId.select).action,
      MenuAction.select(TrackId(1), on: false),
    );
    expect(rowOf(on, MenuItemId.select).title, 'Deselect');
    final off = _menu();
    expect(
      rowOf(off, MenuItemId.favorite).action,
      MenuAction.favorite([TrackId(1)], on: true),
    );
    expect(
      rowOf(off, MenuItemId.select).action,
      MenuAction.select(TrackId(1), on: true),
    );
  });

  test('no album: a dimmed "no album" row', () {
    final row = rowOf(_menu(album: null), MenuItemId.goAlbum);
    expect(row.enabled, isFalse);
    expect(row.subtitle, 'No album');
  });

  test('artists are chips: open under 4, folded from 4, never a page', () {
    final two = rowOf(_menu(artists: ['A', 'B']), MenuItemId.goArtist);
    expect(two.chips.map((c) => c.label), ['A', 'B']);
    expect(two.chipsOpen, isTrue);
    final four = _menu(artists: ['A', 'B', 'C', 'D']);
    final row = rowOf(four, MenuItemId.goArtist);
    expect(row.chips, hasLength(4));
    expect(row.chipsOpen, isFalse);
    expect(four.pages, isEmpty);
    expect(row.subtitle, '4 artists');
  });

  test(
    'album artist row only when the album artists are not all in the song',
    () {
      expect(hasRow(_menu(), MenuItemId.goAlbumArtist), isFalse);
      final spec = _menu(albumArtists: ['Various']);
      final row = rowOf(spec, MenuItemId.goAlbumArtist);
      expect(row.subtitle, 'Various');
      expect(row.action, isA<GoAction>());
    },
  );

  group('origin', () {
    test('album page: no "Go to album"', () {
      final spec = _menu(origin: MenuOrigin.album(albumKeyOf('Blue', 'Miles')));
      expect(hasRow(spec, MenuItemId.goAlbum), isFalse);
      expect(hasRow(spec, MenuItemId.goArtist), isTrue);
    });

    test('another album page keeps the link', () {
      final spec = _menu(
        origin: MenuOrigin.album(albumKeyOf('Other', 'Miles')),
      );
      expect(hasRow(spec, MenuItemId.goAlbum), isTrue);
    });

    test('folder page of the song folder: reveal replaces "Go to folder"', () {
      final spec = _menu(origin: const MenuOrigin.folder(1, 'Blue'));
      expect(hasRow(spec, MenuItemId.goFolder), isFalse);
      final row = rowOf(spec, MenuItemId.reveal);
      expect(row.action, const MenuAction.reveal('/home/u/Music/Blue/1.flac'));
      expect(row.active, isTrue);
    });

    test('folder page above the song folder keeps "Go to folder"', () {
      final spec = _menu(origin: const MenuOrigin.folder(1, ''));
      expect(hasRow(spec, MenuItemId.goFolder), isTrue);
      expect(hasRow(spec, MenuItemId.reveal), isFalse);
    });

    test('reveal is dimmed where the file manager is not available', () {
      final spec = _menu(
        origin: const MenuOrigin.folder(1, 'Blue'),
        canReveal: false,
      );
      expect(rowOf(spec, MenuItemId.reveal).soon, isTrue);
    });

    test('artist page: its artist stays a link, alone or among others', () {
      final page = MenuOrigin.artist(ArtistKey(groupKey('Miles')));
      final alone = _menu(origin: page);
      final solo = _menu(origin: page, artists: ['Miles']);
      expect(rowOf(solo, MenuItemId.goArtist).subtitle, 'Miles');
      expect(hasRow(alone, MenuItemId.goArtist), isTrue);
      final duo = _menu(origin: page, artists: ['Miles', 'Coltrane']);
      expect(rowOf(duo, MenuItemId.goArtist).chips.map((c) => c.label), [
        'Miles',
        'Coltrane',
      ]);
    });

    test('artist page keeps its artist among the album artists', () {
      final page = MenuOrigin.artist(ArtistKey(groupKey('Various')));
      final spec = _menu(origin: page, albumArtists: ['Various']);
      expect(hasRow(spec, MenuItemId.goAlbumArtist), isTrue);
    });

    test('a menu never links to the page it was opened from', () {
      final blue = albumKeyOf('Blue', 'Miles');
      final cases = <MenuOrigin, String>{
        MenuOrigin.album(blue): LibraryLocations.album(blue),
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
