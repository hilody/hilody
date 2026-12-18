import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/online_song_entry.dart';
import 'package:hilody/src/library/ui/menus/online_song_menu_spec.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../browse/support/library_fixture.dart';
import 'menu_fixtures.dart';

const _artistPlace = OnlinePlace(location: '/online/a/1', name: 'The Weeknd');
const _albumPlace = OnlinePlace(location: '/online/al/9', name: 'After Hours');
const _web = 'https://audius.co/weeknd/blinding-lights';

/// Everything the plugin can open for the song.
const _full = OnlineSongLinks(
  artists: [OnlineTextPiece('The Weeknd', place: _artistPlace)],
  album: OnlineAlbum('After Hours', place: _albumPlace),
  webLink: _web,
);

/// The stored ids are missing (an old row): the texts stay plain.
const _oldRow = OnlineSongLinks(
  artists: [OnlineTextPiece('The Weeknd')],
  album: OnlineAlbum('After Hours'),
  webLink: _web,
);

/// What the port gives for a removed plugin: the texts plain, the link kept.
const _plainLink = OnlineSongLinks(
  artists: [OnlineTextPiece('The Weeknd')],
  album: OnlineAlbum('After Hours'),
  webLink: _web,
);

const _noLink = OnlineSongLinks(
  artists: [OnlineTextPiece('The Weeknd', place: _artistPlace)],
  album: OnlineAlbum('After Hours', place: _albumPlace),
);

final _copied = <String>[];
final _opened = <String>[];

OnlineMenuFacts _facts(
  TrackSourceState state,
  OnlineSongLinks? links, {
  String name = 'Audius',
}) => OnlineMenuFacts(
  state: state,
  sourceName: name,
  links: links,
  copyLink: (BuildContext _, String url) async => _copied.add(url),
  openLink: (BuildContext _, String url) async => _opened.add(url),
);

MenuSpec _menu(
  OnlineMenuFacts? facts, {
  MenuOrigin origin = const MenuOrigin.list(),
  bool favorite = false,
  bool inLibrary = false,
  bool isCloud = false,
  String? webUrl,
  String? album = 'After Hours',
  List<String> linkArtists = const ['The Weeknd'],
}) => buildSongMenu(
  SongMenuData(
    info: TrackInfo(
      id: TrackId(1),
      title: 'Blinding Lights',
      status: TrackAvailability.remote,
      relPath: 'x',
      artist: 'The Weeknd',
      album: album,
      durationMs: 200000,
      remote: isCloud
          ? null
          : RemoteTrackInfo(
              sourceId: 2,
              installId: 'audius',
              locator: 'x',
              webUrl: webUrl,
            ),
      cloudSourceUid: isCloud ? 'u1' : null,
      cloudSourceKind: isCloud ? SourceKind.subsonic : null,
    ),
    links: trackLinks(
      artists: linkArtists,
      album: album,
      folder: '',
      sourceName: isCloud ? 'Navidrome' : 'Audius',
    ),
    favorite: favorite,
    selected: false,
    inLibrary: inLibrary,
    online: facts,
  ),
  origin,
  env(),
);

List<List<MenuItemId>> _ids(MenuSpec s) => [
  for (final g in s.groups) [for (final i in g) i.id],
];

const _actions = [
  MenuItemId.playlist,
  MenuItemId.favorite,
  MenuItemId.library,
  MenuItemId.select,
];

void main() {
  setUp(() {
    _copied.clear();
    _opened.clear();
  });

  test('a playable song not in library has the four groups in spec order', () {
    final spec = _menu(_facts(TrackSourceState.available, _full));
    expect(_ids(spec), [
      [MenuItemId.goAlbum, MenuItemId.goArtist],
      [MenuItemId.lyrics],
      _actions,
      [MenuItemId.copyLink, MenuItemId.openOnSource],
    ]);
    expect(spec.queueIds, [TrackId(1)]);
    expect(spec.advanced, isEmpty);
    expect(spec.header.note, 'Audius · 3:20');
    final lib = rowOf(spec, MenuItemId.library);
    expect(lib.title, 'Add to library');
    expect(lib.icon, KIcons.addToLibrary);
    expect(lib.active, isTrue);
  });

  test('plugin song in library uses Library go-to links and Remove row', () {
    final spec = _menu(
      _facts(TrackSourceState.available, _full),
      inLibrary: true,
    );
    expect(_ids(spec), [
      [MenuItemId.goAlbum, MenuItemId.goArtist],
      [MenuItemId.lyrics],
      _actions,
      [MenuItemId.copyLink, MenuItemId.openOnSource],
    ]);
    expect(
      rowOf(spec, MenuItemId.goAlbum).action,
      MenuAction.go(LibraryLocations.album(albumKeyOf('After Hours', 'Miles'))),
    );
    expect(
      rowOf(spec, MenuItemId.goArtist).action,
      MenuAction.go(LibraryLocations.artist(ArtistKey(groupKey('The Weeknd')))),
    );
    final lib = rowOf(spec, MenuItemId.library);
    expect(lib.title, 'Remove from library');
    expect(lib.icon, KIcons.removeFromLibrary);
    expect(lib.active, isTrue);
  });

  test('in-library online song omits album row when missing or on its own album page', () {
    final noAlbum = _menu(
      _facts(TrackSourceState.available, _full),
      inLibrary: true,
      album: null,
    );
    expect(hasRow(noAlbum, MenuItemId.goAlbum), isFalse);
    expect(hasRow(noAlbum, MenuItemId.goArtist), isTrue);

    final ownAlbum = _menu(
      _facts(TrackSourceState.available, _full),
      inLibrary: true,
      origin: MenuOrigin.album(albumKeyOf('After Hours', 'Miles')),
    );
    expect(hasRow(ownAlbum, MenuItemId.goAlbum), isFalse);
    expect(hasRow(ownAlbum, MenuItemId.goArtist), isTrue);
  });

  test(
    'not-in-library go-to rows open the plugin pages with the name as extra',
    () {
      final spec = _menu(_facts(TrackSourceState.available, _full));
      final artist = rowOf(spec, MenuItemId.goArtist);
      expect(artist.title, 'Go to artist: The Weeknd');
      expect(
        artist.action,
        const MenuAction.go('/online/a/1', extra: 'The Weeknd'),
      );
      final album = rowOf(spec, MenuItemId.goAlbum);
      expect(album.title, 'Go to album: After Hours');
      expect(
        album.action,
        const MenuAction.go('/online/al/9', extra: 'After Hours'),
      );
    },
  );

  test(
    'several artists with pages are chips; one that has none is left out',
    () {
      const links = OnlineSongLinks(
        artists: [
          OnlineTextPiece(
            'A',
            place: OnlinePlace(location: '/a', name: 'A'),
          ),
          OnlineTextPiece(' & B', place: null),
          OnlineTextPiece(
            'C',
            place: OnlinePlace(location: '/c', name: 'C'),
          ),
        ],
      );
      final row = rowOf(
        _menu(_facts(TrackSourceState.available, links)),
        MenuItemId.goArtist,
      );
      expect(row.chips.map((c) => c.label), ['A', 'C']);
      expect(row.chips.first.action, const MenuAction.go('/a', extra: 'A'));
    },
  );

  testWidgets(
    'copy and open hand the link to the app, the row says the source',
    (tester) async {
      final spec = _menu(
        _facts(TrackSourceState.available, _full, name: 'Audius'),
      );
      final copy = rowOf(spec, MenuItemId.copyLink);
      final open = rowOf(spec, MenuItemId.openOnSource);
      expect(open.title, 'Open on Audius');
      late BuildContext context;
      await tester.pumpWidget(
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      );
      await (copy.action! as RunAction).run(context);
      await (open.action! as RunAction).run(context);
      expect(_copied, [_web]);
      expect(_opened, [_web]);
    },
  );

  test('a removed plugin shows copy/open disabled when a link is known and keeps library enabled', () {
    final spec = _menu(
      _facts(TrackSourceState.removed, _plainLink),
      inLibrary: true,
    );
    expect(_ids(spec), [
      [MenuItemId.goAlbum, MenuItemId.goArtist],
      [MenuItemId.lyrics],
      _actions,
      [MenuItemId.copyLink, MenuItemId.openOnSource],
    ]);
    expect(rowOf(spec, MenuItemId.copyLink).enabled, isFalse);
    expect(rowOf(spec, MenuItemId.copyLink).action, isNull);
    expect(rowOf(spec, MenuItemId.openOnSource).enabled, isFalse);
    expect(rowOf(spec, MenuItemId.openOnSource).action, isNull);
    expect(rowOf(spec, MenuItemId.library).enabled, isTrue);
    expect(rowOf(spec, MenuItemId.library).title, 'Remove from library');
    expect(spec.queueIds, isEmpty);
    expect(spec.header.note, 'Plugin removed · Audius');

    // Fallback to remote.webUrl when port links are null.
    final fallback = _menu(
      _facts(TrackSourceState.removed, null),
      webUrl: _web,
    );
    expect(rowOf(fallback, MenuItemId.copyLink).enabled, isFalse);
    expect(rowOf(fallback, MenuItemId.openOnSource).enabled, isFalse);

    // No link known at all -> link rows stay out.
    final none = _menu(_facts(TrackSourceState.removed, _noLink));
    expect(hasRow(none, MenuItemId.copyLink), isFalse);
    expect(hasRow(none, MenuItemId.openOnSource), isFalse);
  });

  test(
    'cloud row in library gets Library go-to and Remove, never web links',
    () {
      final spec = _menu(null, isCloud: true, inLibrary: true);
      expect(_ids(spec), [
        [MenuItemId.goAlbum, MenuItemId.goArtist],
        [MenuItemId.lyrics],
        _actions,
      ]);
      expect(hasRow(spec, MenuItemId.copyLink), isFalse);
      expect(hasRow(spec, MenuItemId.openOnSource), isFalse);
      expect(hasRow(spec, MenuItemId.radio), isFalse);
      expect(rowOf(spec, MenuItemId.library).title, 'Remove from library');
    },
  );

  test('cloud row not in library gets no go-to, no web links, and Add row', () {
    final spec = _menu(null, isCloud: true, inLibrary: false);
    expect(_ids(spec), [
      [MenuItemId.lyrics],
      _actions,
    ]);
    expect(hasRow(spec, MenuItemId.goAlbum), isFalse);
    expect(hasRow(spec, MenuItemId.goArtist), isFalse);
    expect(hasRow(spec, MenuItemId.copyLink), isFalse);
    expect(hasRow(spec, MenuItemId.openOnSource), isFalse);
    expect(hasRow(spec, MenuItemId.radio), isFalse);
    expect(rowOf(spec, MenuItemId.library).title, 'Add to library');
  });

  test('a locked source: no footer, shows only the source name', () {
    final spec = _menu(_facts(TrackSourceState.locked, _full));
    expect(spec.queueIds, isEmpty);
    expect(spec.header.note, 'Audius · 3:20');
    expect(hasRow(spec, MenuItemId.select), isTrue);
  });

  test('an old row without ids has no go-to rows when not in library', () {
    final spec = _menu(_facts(TrackSourceState.available, _oldRow));
    expect(hasRow(spec, MenuItemId.goArtist), isFalse);
    expect(hasRow(spec, MenuItemId.goAlbum), isFalse);
    expect(hasRow(spec, MenuItemId.copyLink), isTrue);
  });

  test('a song without a usable link has no link rows', () {
    final spec = _menu(_facts(TrackSourceState.available, _noLink));
    expect(hasRow(spec, MenuItemId.copyLink), isFalse);
    expect(hasRow(spec, MenuItemId.openOnSource), isFalse);
    expect(hasRow(spec, MenuItemId.goArtist), isTrue);
  });

  test('a port that failed drops both linked groups and still opens', () {
    final spec = _menu(_facts(TrackSourceState.available, null));
    expect(_ids(spec), [
      [MenuItemId.lyrics],
      _actions,
    ]);
    expect(spec.queueIds, [TrackId(1)]);
  });

  test('the favourite row follows the state', () {
    final on = rowOf(
      _menu(_facts(TrackSourceState.available, _full), favorite: true),
      MenuItemId.favorite,
    );
    expect(on.icon, KIcons.heartFilled);
    expect(on.title, 'Remove from favorites');
  });

  testWidgets('tapping Add to library sets in_library = 1 and shows toast', (
    tester,
  ) async {
    final db = openTestDb();
    addTearDown(db.close);
    final src = await addSource(
      db,
      kind: SourceKind.plugin,
      name: 'Audius',
      root: 'audius',
    );
    final id = TrackId(
      await addLibraryTrack(
        db,
        source: src,
        locator: 'r-add',
        title: 'Blinding Lights',
        artists: ['The Weeknd'],
        status: TrackStatus.remote,
      ),
    );
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    late BuildContext ctx;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (c) {
                ctx = c;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );

    final spec = buildSongMenu(
      SongMenuData(
        info: TrackInfo(
          id: id,
          title: 'Blinding Lights',
          status: TrackAvailability.remote,
          relPath: 'r-add',
          artist: 'The Weeknd',
          remote: RemoteTrackInfo(
            sourceId: src,
            installId: 'audius',
            locator: 'r-add',
          ),
        ),
        links: trackLinks(
          artists: const ['The Weeknd'],
          album: null,
          folder: '',
        ),
        favorite: false,
        selected: false,
        inLibrary: false,
      ),
      const MenuOrigin.list(),
      env(),
    );

    await (rowOf(spec, MenuItemId.library).action! as RunAction).run(ctx);
    await tester.pumpAndSettle();

    expect(await container.read(libraryMembershipProvider).inLibraryOf([id]), {
      id,
    });
    expect(find.text('Added to library'), findsOneWidget);
  });

  group('rows a page adds', () {
    const remove = MenuItemSpec(
      MenuItemId.playlistRemove,
      icon: KIcons.delete,
      title: 'Remove',
    );

    test('a page row has one slot, right after the first group, always', () {
      for (final facts in [
        _facts(TrackSourceState.available, _full),
        _facts(TrackSourceState.removed, _plainLink),
        _facts(TrackSourceState.locked, _full),
        _facts(TrackSourceState.available, _oldRow),
        _facts(TrackSourceState.available, null),
      ]) {
        final spec = withSongPageRows(
          _menu(facts, inLibrary: true),
          playlistGroup: [remove],
        );
        expect(_ids(spec)[0], [MenuItemId.goAlbum, MenuItemId.goArtist]);
        expect(_ids(spec)[1], [MenuItemId.playlistRemove]);
      }
    });

    test('the Now Playing choices leave Select and the footer out', () {
      final spec = withSongPageRows(
        _menu(_facts(TrackSourceState.available, _full)),
        selectRow: false,
        queueButtons: false,
      );
      expect(hasRow(spec, MenuItemId.select), isFalse);
      expect(spec.queueIds, isEmpty);
    });
  });
}
