import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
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
  bool plugin = false,
}) => TrackInfo(
  id: TrackId(id),
  title: title,
  artist: artist,
  album: album,
  playCount: playCount,
  status: plugin ? TrackAvailability.remote : TrackAvailability.present,
  relPath: '$id.mp3',
  remote: plugin
      ? const RemoteTrackInfo(sourceId: 1, installId: 'audius', locator: 'x')
      : null,
);

Neighbour _known(int id) =>
    KnownNeighbour(QueueItem(entryId: id, trackId: TrackId(id), sortKey: 'a'));

class _World {
  const _World(this.current, this.next, this.infos);

  final int current;
  final Neighbour next;

  /// A song missing here is still being read.
  final Map<int, TrackInfo> infos;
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
  Map<int, TrackInfo>? infos,
  double inset = 0,
  bool settle = true,
}) async {
  final world = NotifierProvider<_Live, _World>(
    () =>
        _Live(_World(1, next ?? _known(2), infos ?? {1: _shape, 2: _blinding})),
  );
  final container = ProviderContainer(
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
        final info = ref.watch(world.select((w) => w.infos[id.value]));
        if (info != null) return Stream.value(info);
        final never = StreamController<TrackInfo?>();
        ref.onDispose(never.close);
        return never.stream;
      }),
      upNextProvider.overrideWith((ref) => ref.watch(world).next),
      remoteSourcesProvider.overrideWithValue(
        RemoteSources(const {
          'audius': RemoteSourceEntry(
            name: 'Audius',
            live: true,
            account: null,
            locked: false,
          ),
        }),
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
          data: MediaQuery.of(context)
              .copyWith(viewPadding: EdgeInsets.only(bottom: inset)),
          child: app!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Localizations.override(
              context: context,
              locale: const Locale('vi'),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: NowPlayingDeck(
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
}
