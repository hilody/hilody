import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart'
    show RenderFittedBox, RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/info/release_date.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/media/domain/track_art.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/queue_neighbours.dart';
import 'package:hilody/src/playback/domain/queue_state.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/state/up_next_provider.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

TrackInfo _info(
  int id,
  String title, {
  String? artist = 'Ed Sheeran',
  String? album = 'Divide',
  int playCount = 0,
  int? durationMs,
  bool plugin = false,
}) => TrackInfo(
  id: TrackId(id),
  title: title,
  artist: artist,
  album: album,
  playCount: playCount,
  durationMs: durationMs,
  status: plugin ? TrackAvailability.remote : TrackAvailability.present,
  relPath: '$id.mp3',
  remote: plugin
      ? const RemoteTrackInfo(sourceId: 1, installId: 'audius', locator: 'x')
      : null,
);

Neighbour _known(int id) =>
    KnownNeighbour(QueueItem(entryId: id, trackId: TrackId(id), sortKey: 'a'));

class _World {
  const _World(this.current, this.next, this.infos, [this.failing = const {}]);

  final int current;
  final Neighbour next;

  /// A song missing here is still being read; a null one is gone.
  final Map<int, TrackInfo?> infos;

  /// Songs whose read fails.
  final Set<int> failing;
}

class _Live extends Notifier<_World> {
  _Live(this.start);

  final _World start;

  @override
  _World build() => start;

  void set(_World world) => state = world;
}

final _shape = _info(1, 'Shape of You', playCount: 42);
final _blinding = _info(2, 'Blinding Lights', artist: 'The Weeknd');

class _Deck {
  _Deck(this.container, this.world);

  final ProviderContainer container;
  final NotifierProvider<_Live, _World> world;
  var queue = 0;
  var info = 0;

  Future<void> set(WidgetTester tester, _World next) async {
    container.read(world.notifier).set(next);
    await tester.pumpAndSettle();
  }
}

Future<_Deck> _pump(
  WidgetTester tester, {
  Neighbour? next,
  Map<int, TrackInfo?>? infos,
  Set<int> failing = const {},
  RemoteSources? sources,
  double inset = 0,
  bool rowsFail = false,
  bool settle = true,
  double? row,
  Upcoming upcoming = const Upcoming([], 0),
  double textScale = 1,
  TextScaler? scaler,
  String language = 'vi',
  SongDetails? details,
}) async {
  final world = NotifierProvider<_Live, _World>(
    () => _Live(
      _World(1, next ?? _known(2), infos ?? {1: _shape, 2: _blinding}, failing),
    ),
  );
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      nowPlayingProvider.overrideWith(
        (ref) => Stream.value(
          NowPlaying(
            entryId: 1,
            trackId: TrackId(ref.watch(world.select((w) => w.current))),
          ),
        ),
      ),
      trackInfoProvider.overrideWith((ref, id) {
        final (read, info, fails) = ref.watch(
          world.select(
            (w) => (
              w.infos.containsKey(id.value),
              w.infos[id.value],
              w.failing.contains(id.value),
            ),
          ),
        );
        if (fails) return Stream.error(StateError('read failed'));
        if (read) return Stream.value(info);
        final never = StreamController<TrackInfo?>();
        ref.onDispose(never.close);
        return never.stream;
      }),
      upNextProvider.overrideWith((ref) => ref.watch(world).next),
      songCardDetailsProvider.overrideWith((ref, id) => Stream.value(details)),
      upcomingProvider.overrideWith((ref, limit) => upcoming),
      remoteSourcesProvider.overrideWithValue(
        sources ??
            RemoteSources(const {
              'audius': RemoteSourceEntry(
                name: 'Audius',
                live: true,
                account: null,
                locked: false,
              ),
            }),
      ),
      streamingPluginRowsProvider.overrideWith(
        (ref) => rowsFail
            ? Stream.error(StateError('rows failed'))
            : StreamController<List<StreamingPluginRow>>().stream,
      ),
    ],
  );
  addTearDown(container.dispose);
  final deck = _Deck(container, world);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            viewPadding: EdgeInsets.only(bottom: inset),
            textScaler: scaler ?? TextScaler.linear(textScale),
          ),
          child: app!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Localizations.override(
              context: context,
              locale: Locale(language),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: NowPlayingDeck(
                  row: row,
                  onQueue: () => deck.queue++,
                  onInfo: () => deck.info++,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return deck;
}

/// The one button of the deck, named after the shown page.
Finder _shows(String label) => find.bySemanticsLabel(label);

const _next = 'Bài tiếp theo, Blinding Lights – The Weeknd';

/// Large text as Android scales it: small sizes grow more than large ones.
class _NonLinear extends TextScaler {
  const _NonLinear();

  @override
  double scale(double fontSize) => fontSize <= 12
      ? 2 * fontSize
      : fontSize >= 30
      ? fontSize + 8
      : 24 + (fontSize - 12) * 14 / 18;

  @override
  double get textScaleFactor => 2;
}

Future<void> _toInfo(WidgetTester tester) async {
  await tester.drag(find.byType(KBottomDeck), const Offset(120, 0));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens on what plays next, with its cover; a tap opens the '
      'queue', (tester) async {
    final handle = tester.ensureSemantics();
    final deck = await _pump(tester);
    expect(_shows(_next), findsOneWidget);
    expect(tester.widget<TrackCover>(find.byType(TrackCover)).decodeSize, 28);
    expect(tester.getSize(find.byType(TrackCover)), const Size(28, 28));
    await tester.tap(find.byType(KPressable));
    await tester.pumpAndSettle();
    expect((deck.queue, deck.info), (1, 0));
    handle.dispose();
  });

  testWidgets('Thông tin of a library song: album and listens; a tap opens '
      'the song info', (tester) async {
    final handle = tester.ensureSemantics();
    final deck = await _pump(tester);
    await _toInfo(tester);
    expect(_shows('Thông tin bài, Divide · đã nghe 42 lần'), findsOneWidget);
    await tester.tap(find.byType(KPressable));
    await tester.pumpAndSettle();
    expect((deck.queue, deck.info), (0, 1));
    handle.dispose();
  });

  testWidgets('never played: the album only', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, infos: {1: _info(1, 'Perfect'), 2: _blinding});
    await _toInfo(tester);
    expect(_shows('Thông tin bài, Divide'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a plugin song: the source name only', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      infos: {1: _info(1, 'Perfect', plugin: true, playCount: 7), 2: _blinding},
    );
    await _toInfo(tester);
    expect(_shows('Thông tin bài, Audius'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a plugin song whose plugin rows cannot be read: unknown, no '
      'skeleton', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      infos: {1: _info(1, 'Perfect', plugin: true), 2: _blinding},
      sources: RemoteSources.unknown,
      rowsFail: true,
      settle: false,
    );
    await tester.drag(find.byType(KBottomDeck), const Offset(120, 0));
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('vi'));
    expect(_shows('Thông tin bài, ${l10n.libraryInfoUnknown}'), findsOneWidget);
    expect(find.byType(KSkeletonLine), findsNothing);
    handle.dispose();
  });

  testWidgets('the end of the queue and a reshuffled pass say so, and still '
      'open the queue', (tester) async {
    final handle = tester.ensureSemantics();
    final deck = await _pump(tester, next: const NoNeighbour());
    expect(_shows('Bài tiếp theo, Hết hàng đợi'), findsOneWidget);
    expect(find.byType(TrackCover), findsNothing);
    await tester.tap(find.byType(KPressable));
    await tester.pumpAndSettle();
    await deck.set(tester, _World(1, const UnknownNeighbour(), {1: _shape}));
    expect(_shows('Bài tiếp theo, Trộn lại từ đầu'), findsOneWidget);
    await tester.tap(find.byType(KPressable));
    await tester.pumpAndSettle();
    expect(deck.queue, 2);
    handle.dispose();
  });

  testWidgets('not read yet: a skeleton line in a card of the same height, '
      'that still opens the queue', (tester) async {
    final deck = await _pump(tester, infos: const {}, settle: false);
    // One for each page.
    expect(find.byType(KSkeletonLine), findsNWidgets(2));
    final size = tester.getSize(find.byType(KBottomDeck));
    await tester.tap(find.byType(KPressable));
    await tester.pumpAndSettle();
    expect(deck.queue, 1);
    await deck.set(tester, _World(1, _known(2), {1: _shape, 2: _blinding}));
    expect(find.byType(KSkeletonLine), findsNothing);
    expect(tester.getSize(find.byType(KBottomDeck)), size);
  });

  testWidgets('a song without an artist shows its title alone', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      infos: {1: _shape, 2: _info(2, 'Blinding Lights', artist: null)},
    );
    expect(_shows('Bài tiếp theo, Blinding Lights'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('neither album nor listens: unknown', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      infos: {1: _info(1, 'Perfect', album: null), 2: _blinding},
    );
    await _toInfo(tester);
    expect(_shows('Thông tin bài, Không rõ'), findsOneWidget);
    handle.dispose();
  });

  for (final (name, failing, infos) in [
    ('a failed read', {1, 2}, <int, TrackInfo?>{}),
    ('a song that is gone', <int>{}, <int, TrackInfo?>{1: null, 2: null}),
  ]) {
    testWidgets('$name shows unknown, opens, and recovers', (tester) async {
      final handle = tester.ensureSemantics();
      final deck = await _pump(tester, infos: infos, failing: failing);
      expect(find.byType(KSkeletonLine), findsNothing);
      expect(_shows('Bài tiếp theo, Không rõ'), findsOneWidget);
      await tester.tap(find.byType(KPressable));
      await _toInfo(tester);
      expect(_shows('Thông tin bài, Không rõ'), findsOneWidget);
      await tester.tap(find.byType(KPressable));
      await tester.pumpAndSettle();
      expect((deck.queue, deck.info), (1, 1));
      await deck.set(tester, _World(1, _known(2), {1: _shape, 2: _blinding}));
      expect(_shows('Thông tin bài, Divide · đã nghe 42 lần'), findsOneWidget);
      handle.dispose();
    });
  }

  testWidgets('a plugin whose name is not known: unknown once the sources are '
      'read', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      infos: {1: _info(1, 'Perfect', plugin: true), 2: _blinding},
      sources: RemoteSources(const {}),
    );
    await _toInfo(tester);
    expect(_shows('Thông tin bài, Không rõ'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a plugin song while the sources load: a skeleton', (
    tester,
  ) async {
    await _pump(
      tester,
      infos: {1: _info(1, 'Perfect', plugin: true), 2: _blinding},
      sources: RemoteSources.unknown,
      settle: false,
    );
    expect(find.byType(KSkeletonLine), findsOneWidget);
  });

  testWidgets('the next page shows the art of the next song', (tester) async {
    await _pump(tester);
    final art = tester.widget<TrackCover>(find.byType(TrackCover)).art;
    expect(art, TrackArt.of(_blinding));
    expect(art, isNot(TrackArt.of(_shape)));
  });

  testWidgets('a song change keeps the Thông tin page', (tester) async {
    final handle = tester.ensureSemantics();
    final deck = await _pump(tester);
    await _toInfo(tester);
    await deck.set(
      tester,
      _World(2, const NoNeighbour(), {
        2: _info(2, 'Blinding Lights', album: 'After Hours', playCount: 3),
      }),
    );
    expect(
      _shows('Thông tin bài, After Hours · đã nghe 3 lần'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('takes the bottom view padding, the row above it', (
    tester,
  ) async {
    await _pump(tester, inset: 34);
    expect(tester.getSize(find.byType(KBottomDeck)).height, 73 + 34);
    expect(
      tester.getRect(find.byType(KPressable)).bottom,
      tester.getRect(find.byType(KBottomDeck)).bottom - 34,
    );
  });

  /// The songs of the tall queue page, top to bottom.
  List<String> titles(WidgetTester tester) {
    final found = find.descendant(
      of: find.byType(KBottomDeck),
      matching: find.textContaining(RegExp(r'^Song \d$')),
    );
    final at = [
      for (final e in found.evaluate())
        (
          (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
          (e.widget as Text).data!,
        ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final t in at) t.$2];
  }

  Map<int, TrackInfo?> songs() => {
    1: _shape,
    for (var i = 2; i <= 6; i++) i: _info(i, 'Song $i'),
  };

  // The queue comes round: what plays after the last song is the first.
  const wrapped = Upcoming([TrackId(5), TrackId(6), TrackId(2), TrackId(3)], 2);

  SongDetails facts({
    String? album = 'Divide',
    int? year = 2017,
    String? genre = 'Pop',
    int playCount = 42,
    int? lastPlayedAt,
    RemoteTrackInfo? remote,
    ReleaseDate? released,
  }) => SongDetails(
    id: const TrackId(1),
    title: 'Shape of You',
    status: remote == null ? SongFileStatus.present : SongFileStatus.remote,
    addedAt: DateTime(2021, 3, 5, 12).millisecondsSinceEpoch,
    folder: null,
    album: album,
    year: year,
    genre: genre,
    playCount: playCount,
    lastPlayedAt: lastPlayedAt,
    remote: remote,
    releaseDate: released,
  );

  final listened = DateTime(2020, 4, 6, 12).millisecondsSinceEpoch;

  /// Songs whose title and artist are cut on any phone.
  Map<int, TrackInfo?> longSongs() => {
    1: _shape,
    for (var i = 2; i <= 6; i++)
      i: _info(i, 'Song $i ${'of a very long name ' * 4}', artist: 'A ' * 60),
  };
  const following = Upcoming([
    TrackId(2),
    TrackId(3),
    TrackId(4),
    TrackId(5),
    TrackId(6),
  ], 5);

  testWidgets('a tall queue page lists the next song first, then what the '
      'queue says follows it', (tester) async {
    await _pump(
      tester,
      next: _known(5),
      infos: songs(),
      upcoming: wrapped,
      row: 176,
    );
    expect(titles(tester), ['Song 5', 'Song 6', 'Song 2', 'Song 3']);
    expect(find.text('Next up · 2 left'), findsNothing);
    expect(find.text('Tiếp theo · còn 2 bài'), findsOneWidget);
  });

  testWidgets('a row too low for two songs of the usual height gives its '
      'height to two', (tester) async {
    await _pump(
      tester,
      next: _known(5),
      infos: songs(),
      upcoming: wrapped,
      row: 90,
    );
    expect(titles(tester), ['Song 5', 'Song 6']);
    expect(find.byType(KGroundFade), findsNothing);
    final first = tester.getRect(find.text('Song 5'));
    final second = tester.getRect(find.text('Song 6'));
    final covers = find.byType(TrackCover);
    expect(covers, findsNWidgets(2));
    // Both rows alike: the covers stand one row apart, as the titles do.
    expect(
      tester.getCenter(covers.at(1)).dy - tester.getCenter(covers.at(0)).dy,
      closeTo(second.top - first.top, .001),
    );
    expect(
      tester.getRect(covers.at(1)).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(KBottomDeck)).bottom),
    );
  });

  testWidgets('a row with room for two songs keeps their usual height, a '
      'third faded under them', (tester) async {
    await _pump(
      tester,
      next: _known(5),
      infos: songs(),
      upcoming: wrapped,
      row: 112,
    );
    expect(titles(tester), ['Song 5', 'Song 6', 'Song 2']);
    final covers = find.byType(TrackCover);
    expect(
      tester.getCenter(covers.at(1)).dy - tester.getCenter(covers.at(0)).dy,
      closeTo(46, .001),
    );
    expect(find.byType(KGroundFade), findsOneWidget);
  });

  for (final (scale, lengths) in [(1.0, 1), (2.0, 0)]) {
    testWidgets('text ×$scale: a tall queue row has the artist under the '
        'title and ${lengths == 1 ? 'the' : 'no'} length', (tester) async {
      await _pump(
        tester,
        infos: {
          1: _shape,
          2: _info(
            2,
            'Blinding Lights',
            artist: 'The Weeknd',
            durationMs: 200000,
          ),
        },
        row: 176,
        textScale: scale,
      );
      expect(
        tester.getRect(find.text('The Weeknd')).top,
        greaterThanOrEqualTo(
          tester.getRect(find.text('Blinding Lights')).bottom - .001,
        ),
      );
      expect(find.text('3:20'), findsNWidgets(lengths));
    });
  }

  testWidgets('text that is not scaled in proportion: the queue rows and the '
      'tiles hold their lines', (tester) async {
    await _pump(
      tester,
      infos: longSongs(),
      upcoming: following,
      details: facts(lastPlayedAt: listened),
      row: 176,
      scaler: const _NonLinear(),
    );
    expect(tester.takeException(), isNull);
    await _toInfo(tester);
    final tile = tester.getRect(
      find
          .ancestor(of: find.text('Album'), matching: find.byType(DecoratedBox))
          .first,
    );
    expect(
      tester.getRect(find.text('Album')).top,
      greaterThanOrEqualTo(tile.top),
    );
    expect(
      tester.getRect(find.text('Divide')).bottom,
      lessThanOrEqualTo(tile.bottom),
    );
  });

  for (final (row, lines) in [(90.0, 1), (144.0, 2)]) {
    testWidgets('text that is not scaled in proportion: the end of the queue '
        'takes $lines lines in a row of $row', (tester) async {
      await _pump(
        tester,
        next: const NoNeighbour(),
        row: row,
        scaler: const _NonLinear(),
      );
      expect(tester.widget<Text>(find.text('Hết hàng đợi')).maxLines, lines);
    });
  }

  testWidgets('a tall queue page: no artist leaves the title alone in the '
      'middle of the row, a song that is gone reads as unknown', (
    tester,
  ) async {
    await _pump(
      tester,
      next: _known(5),
      infos: {1: _shape, 5: _info(5, 'Song 5', artist: null), 6: null},
      upcoming: const Upcoming([TrackId(5), TrackId(6)], 1),
      row: 176,
    );
    expect(
      tester.getCenter(find.text('Song 5')).dy,
      closeTo(tester.getCenter(find.byType(TrackCover).first).dy, .001),
    );
    expect(find.text('Không rõ'), findsOneWidget);
  });

  testWidgets('a tall queue page says that the queue ends', (tester) async {
    await _pump(tester, next: const NoNeighbour(), row: 144);
    expect(find.text('Hết hàng đợi'), findsOneWidget);
    expect(find.byType(TrackCover), findsNothing);
  });

  const names = [
    'Album',
    'Số lần nghe',
    'Năm',
    'Thể loại',
    'Nghe gần nhất',
    'Ngày thêm',
    'Nguồn',
    'Ngày phát hành',
  ];

  /// The names of the tiles on the page.
  List<String> tiles() => [
    for (final name in names)
      if (find.text(name).evaluate().isNotEmpty) name,
  ];

  double wide(WidgetTester tester, String name) => tester
      .getSize(
        find
            .ancestor(of: find.text(name), matching: find.byType(DecoratedBox))
            .first,
      )
      .width;

  testWidgets('the words stand in the middle of a tile', (tester) async {
    await _pump(tester, details: facts(lastPlayedAt: listened), row: 176);
    await _toInfo(tester);
    final tile = tester.getRect(
      find
          .ancestor(of: find.text('Album'), matching: find.byType(DecoratedBox))
          .first,
    );
    final over = tester.getRect(find.text('Album')).top - tile.top;
    final under = tile.bottom - tester.getRect(find.text('Divide')).bottom;
    expect(over, greaterThan(8));
    expect(over, moreOrLessEquals(under, epsilon: 1));
  });

  testWidgets('a tall info page: a tile for each fact, the album as wide as '
      'the short ones leave', (tester) async {
    await _pump(tester, details: facts(lastPlayedAt: listened), row: 176);
    await _toInfo(tester);
    expect(tiles(), names.sublist(0, 6));
    expect(wide(tester, 'Album'), greaterThan(wide(tester, 'Năm')));
    expect(find.text('06/04/2020'), findsOneWidget);
    expect(find.text('05/03/2021'), findsOneWidget);
  });

  for (final (gone, details) in [
    ('Album', facts(album: null, lastPlayedAt: listened)),
    ('Số lần nghe', facts(playCount: 0, lastPlayedAt: listened)),
    ('Năm', facts(year: null, lastPlayedAt: listened)),
    ('Thể loại', facts(genre: null, lastPlayedAt: listened)),
    ('Nghe gần nhất', facts()),
  ]) {
    testWidgets('a tall info page without $gone drops that tile alone', (
      tester,
    ) async {
      await _pump(tester, details: details, row: 176);
      await _toInfo(tester);
      expect(tiles(), [
        for (final name in names.sublist(0, 6))
          if (name != gone) name,
      ]);
    });
  }

  const remote = RemoteTrackInfo(
    sourceId: 1,
    installId: 'audius',
    locator: 'x',
  );

  testWidgets('a tall info page of an online song: its source and release '
      'date', (tester) async {
    await _pump(
      tester,
      details: facts(
        year: null,
        remote: remote,
        released: const ReleaseDate(year: 2019, month: 3, day: 9),
      ),
      row: 176,
    );
    await _toInfo(tester);
    expect(tiles(), ['Nguồn', 'Ngày phát hành']);
    expect(find.text('09/03/2019'), findsOneWidget);
  });

  testWidgets('a tall info page with no fact at all says so', (tester) async {
    await _pump(
      tester,
      sources: RemoteSources(const {}),
      details: facts(year: null, remote: remote),
      row: 176,
    );
    await _toInfo(tester);
    expect(tiles(), isEmpty);
    expect(find.text('Không rõ'), findsOneWidget);
  });

  testWidgets('a tall info page at large text: two tiles to a row, alike', (
    tester,
  ) async {
    await _pump(
      tester,
      details: facts(lastPlayedAt: listened),
      row: 176,
      textScale: 2,
    );
    await _toInfo(tester);
    expect(tiles(), ['Album', 'Số lần nghe']);
    expect(wide(tester, 'Album'), closeTo(wide(tester, 'Số lần nghe'), 0.01));
    expect(tester.takeException(), isNull);
  });

  // The whole song rows of a deck 82, 144 and 176 high, by text scale.
  final wholeRows = {
    1.0: [2, 3, 3],
    1.3: [1, 2, 3],
    1.6: [1, 2, 2],
    2.0: [1, 1, 2],
  };
  const heights = [82.0, 144.0, 176.0];
  for (final MapEntry(key: scale, value: counts) in wholeRows.entries) {
    for (final inset in [0.0, 24.0, 34.0, 48.0]) {
      for (final (i, height) in heights.indexed) {
        testWidgets('text ×$scale, bar $inset, row $height: the whole songs '
            'and the tiles stand above the bar', (tester) async {
          await _pump(
            tester,
            infos: longSongs(),
            upcoming: following,
            details: facts(lastPlayedAt: listened),
            row: height,
            inset: inset,
            textScale: scale,
          );
          expect(tester.takeException(), isNull);
          final limit = tester.getRect(find.byType(KBottomDeck)).bottom - inset;
          final covers = [
            for (final e in find.byType(TrackCover).evaluate())
              tester.getRect(find.byWidget(e.widget)),
          ];
          final above = [
            for (final cover in covers)
              if (cover.bottom <= limit) cover,
          ];
          expect(above, hasLength(counts[i]));
          final fades = find.byType(KGroundFade);
          if (scale >= 1.6) {
            expect(fades, findsNothing);
          } else if (fades.evaluate().isNotEmpty) {
            final from = tester.getRect(fades).top;
            expect(above.last.bottom, lessThanOrEqualTo(from));
            expect(tester.getRect(fades).bottom, limit + inset);
          }
          await _toInfo(tester);
          expect(tester.takeException(), isNull);
          final tiles = find.descendant(
            of: find.byType(KBottomDeck),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is DecoratedBox &&
                  (w.decoration as BoxDecoration).borderRadius == KRadius.sm,
            ),
          );
          expect(tiles, findsWidgets);
          for (var t = 0; t < tiles.evaluate().length; t++) {
            expect(
              tester.getRect(tiles.at(t)).bottom,
              lessThanOrEqualTo(limit),
            );
          }
        });
      }
    }
  }

  testWidgets('three whole songs with a fourth faded from their end', (
    tester,
  ) async {
    await _pump(tester, infos: longSongs(), upcoming: following, row: 144);
    final covers = find.byType(TrackCover);
    expect(covers, findsNWidgets(4));
    final from = tester.getRect(find.byType(KGroundFade)).top;
    expect(tester.getRect(covers.at(2)).bottom, lessThanOrEqualTo(from));
    expect(tester.getRect(covers.at(3)).top, greaterThanOrEqualTo(from));
  });

  testWidgets(
    'the fade over the songs repaints while a swipe carries the page',
    (tester) async {
      await _pump(tester, infos: longSongs(), upcoming: following, row: 144);
      final fade = tester
          .renderObject<RenderRepaintBoundary>(
            find.descendant(
              of: find.byType(KGroundFade),
              matching: find.byType(RepaintBoundary),
            ),
          )
          .child!;
      expect(fade.debugNeedsPaint, isFalse);
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(KBottomDeck)),
      );
      await finger.moveBy(const Offset(40, 0));
      await finger.moveBy(const Offset(10, 0));
      expect(fade.debugNeedsPaint, isTrue);
      await finger.cancel();
      await tester.pumpAndSettle();
    },
  );

  // Last: the faces stay loaded for the rest of the file.
  group('with the real faces', () {
    setUpAll(() async {
      final loader = FontLoader('Nunito');
      for (final face in ['Regular', 'Medium', 'Bold']) {
        final bytes = File('assets/fonts/Nunito-$face.ttf').readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await loader.load();
    });

    final online = facts(
      year: null,
      remote: remote,
      released: const ReleaseDate(year: 2020, month: 12, day: 28),
    );
    final local = facts(
      playCount: 1234,
      lastPlayedAt: DateTime(2020, 12, 28, 12).millisecondsSinceEpoch,
    );
    for (final width in [360.0, 393.0]) {
      for (final scale in [1.0, 1.3]) {
        for (final language in ['vi', 'en']) {
          for (final (kind, details) in [
            ('local', local),
            ('online', online),
          ]) {
            testWidgets('$width, ×$scale, $language, $kind song: every fact '
                'of the short tiles is whole', (tester) async {
              tester.view.physicalSize = Size(width, 800);
              tester.view.devicePixelRatio = 1;
              addTearDown(tester.view.reset);
              await _pump(
                tester,
                details: details,
                language: language,
                row: 144,
                textScale: scale,
              );
              await _toInfo(tester);
              expect(tester.takeException(), isNull);
              final fitted = find.descendant(
                of: find.byType(KBottomDeck),
                matching: find.byType(FittedBox),
              );
              // Six facts, or a source and a date: every name, and the value
              // of each short one.
              expect(fitted, findsNWidgets(kind == 'local' ? 10 : 3));
              for (final e in fitted.evaluate()) {
                final box = e.renderObject! as RenderFittedBox;
                final text = box.child! as RenderParagraph;
                final words = text.text.toPlainText();
                expect(
                  text.size.width,
                  greaterThanOrEqualTo(
                    text.getMaxIntrinsicWidth(double.infinity) - .5,
                  ),
                  reason: '$words is cut',
                );
                if (scale == 1) {
                  expect(
                    text.size.width,
                    lessThanOrEqualTo(box.size.width / .9),
                    reason: '$words is drawn much smaller',
                  );
                }
              }
              // A date is whole whatever draws it.
              for (final date in ['28/12/2020', '05/03/2021']) {
                for (final e in find.text(date).evaluate()) {
                  final text = tester.renderObject<RenderParagraph>(
                    find.byElementPredicate((other) => other == e),
                  );
                  expect(
                    text.size.width,
                    greaterThanOrEqualTo(
                      text.getMaxIntrinsicWidth(double.infinity) - .5,
                    ),
                    reason: '$date is cut',
                  );
                }
              }
            });
          }
        }
      }
    }
  });
}
