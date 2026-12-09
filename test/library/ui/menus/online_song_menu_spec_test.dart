import 'package:flutter/widgets.dart' show BuildContext, Builder, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/menus/menu_model.dart';
import 'package:kanaru/src/library/ui/menus/menu_origin.dart';
import 'package:kanaru/src/library/ui/menus/online_song_entry.dart';
import 'package:kanaru/src/library/ui/menus/online_song_menu_spec.dart';
import 'package:kanaru/src/library/ui/menus/song_menu.dart';
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show KIcons;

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
}) => buildSongMenu(
  SongMenuData(
    info: TrackInfo(
      id: TrackId(1),
      title: 'Blinding Lights',
      status: TrackAvailability.remote,
      relPath: 'x',
      artist: 'The Weeknd',
      album: 'After Hours',
      durationMs: 200000,
      remote: const RemoteTrackInfo(
        sourceId: 2,
        installId: 'audius',
        locator: 'x',
      ),
    ),
    links: trackLinks(
      artists: const [],
      album: null,
      folder: '',
      sourceName: 'Audius',
    ),
    favorite: favorite,
    selected: false,
    online: facts,
  ),
  origin,
  env(),
);

List<List<MenuItemId>> _ids(MenuSpec s) => [
  for (final g in s.groups) [for (final i in g) i.id],
];

const _first = [MenuItemId.favorite, MenuItemId.playlist, MenuItemId.select];

void main() {
  setUp(() {
    _copied.clear();
    _opened.clear();
  });

  test('a playable song has the four groups of the picture, in order', () {
    final spec = _menu(_facts(TrackSourceState.available, _full));
    expect(_ids(spec), [
      _first,
      [MenuItemId.lyrics],
      [MenuItemId.goArtist, MenuItemId.goAlbum],
      [MenuItemId.copyLink, MenuItemId.openOnSource],
    ]);
    expect(spec.queueIds, [TrackId(1)]);
    expect(spec.advanced, isEmpty);
    expect(spec.header.note, 'Audius · 3:20');
  });

  test('the go-to rows open the plugin pages with the name as extra', () {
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
  });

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

  test('a removed plugin: no pages, no footer, the link stays', () {
    final spec = _menu(_facts(TrackSourceState.removed, _plainLink));
    expect(_ids(spec), [
      _first,
      [MenuItemId.lyrics],
      [MenuItemId.copyLink, MenuItemId.openOnSource],
    ]);
    expect(spec.queueIds, isEmpty);
    expect(spec.header.note, 'Plugin removed · Audius');
  });

  test('a locked source: no footer, shows only the source name', () {
    final spec = _menu(_facts(TrackSourceState.locked, _full));
    expect(spec.queueIds, isEmpty);
    expect(spec.header.note, 'Audius · 3:20');
    expect(hasRow(spec, MenuItemId.select), isTrue);
  });

  test('an old row without ids has no go-to rows', () {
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
      _first,
      [MenuItemId.lyrics],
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

  group('rows a page adds', () {
    const remove = MenuItemSpec(
      MenuItemId.playlistRemove,
      icon: KIcons.delete,
      title: 'Remove',
    );

    test('a playlist row comes right after Go to', () {
      final spec = withSongPageRows(
        _menu(_facts(TrackSourceState.available, _full)),
        playlistGroup: [remove],
      );
      expect(_ids(spec).map((g) => g.first).toList(), [
        MenuItemId.favorite,
        MenuItemId.lyrics,
        MenuItemId.goArtist,
        MenuItemId.playlistRemove,
        MenuItemId.copyLink,
      ]);
    });

    test('without Go to, they follow the first group', () {
      final spec = withSongPageRows(
        _menu(_facts(TrackSourceState.removed, _oldRow)),
        playlistGroup: [remove],
      );
      expect(_ids(spec)[1], [MenuItemId.playlistRemove]);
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
