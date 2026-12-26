import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../router/online_over_tabs_support.dart'
    show OverTabsRig, pumpOverTabs;
import '../../state/detail/detail_support.dart' show song;
import '../menus/menu_support.dart';
import '../online_ui_support.dart' show audius, sourceId;

const _list = SearchListKey((installId: sourceId, query: 'q'));

/// The plugin list as a test drives it: loading until [resolve] is called.
class _SourceGate extends Notifier<AsyncValue<PluginRow?>> {
  @override
  AsyncValue<PluginRow?> build() => const AsyncLoading();

  void resolve(PluginRow? row) => state = AsyncData(row);
}

final _sourceGate = NotifierProvider<_SourceGate, AsyncValue<PluginRow?>>(
  _SourceGate.new,
);

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

OnlineCard _song(String id, String title, {bool lyrics = false}) => OnlineCard(
  kind: OnlineCardKind.track,
  id: id,
  title: title,
  artist: 'Ed Sheeran',
  hasLyrics: lyrics,
  duration: const Duration(minutes: 3, seconds: 53),
);

OnlineCard _other(OnlineCardKind kind, String id, String title) =>
    OnlineCard(kind: kind, id: id, title: title, artist: 'The Weeknd');

/// A ranked list of mixed cards: songs at places 1, 3 and 5, an album at 2
/// and a playlist at 4. Every row is told its place in the whole list.
final _mixed = [
  _song('s1', 'Shape of You'),
  _other(OnlineCardKind.album, 'al', 'After Hours'),
  _song('s3', 'Blinding Lights'),
  _other(OnlineCardKind.playlist, 'pl', "Today's Top Hits"),
  _song('s5', 'Perfect'),
];

Widget _ranked(KRowNumberStyle style) => KRowNumberStyleScope(
  style: style,
  child: Column(
    children: [
      for (var i = 0; i < _mixed.length; i++)
        SizedBox(
          height: 80,
          child: OnlineCardRow(
            card: _mixed[i],
            listKey: _list,
            rank: i + 1,
            positionMax: _mixed.length,
            onPlay: () {},
          ),
        ),
    ],
  ),
);

List<KMediaCard> _cards(WidgetTester tester) =>
    tester.widgetList<KMediaCard>(find.byType(KMediaCard)).toList();

void main() {
  testWidgets('in a ranked list only songs are numbered, by their place in '
      'the whole list', (tester) async {
    await MenuRig().pump(tester, _ranked(KRowNumberStyle.onCover));
    final cards = _cards(tester);
    expect(cards.map((c) => c.position), [1, null, 3, null, 5]);
    expect(cards.map((c) => c.ranked), [true, false, true, false, true]);
    expect(cards.map((c) => c.positionMax), everyElement(5));
    // Every row keeps its cover; the badges are on the songs only.
    expect(find.byType(KCover), findsNWidgets(5));
    final badges = tester
        .widgetList<KCoverNumberBadge>(find.byType(KCoverNumberBadge))
        .toList();
    expect(badges.map((b) => b.number), [1, 3, 5]);
    // The top three of the chart are emphasised.
    expect(badges.map((b) => b.top), [true, true, false]);
  });

  testWidgets('in the column style the non-song rows keep their cover', (
    tester,
  ) async {
    await MenuRig().pump(tester, _ranked(KRowNumberStyle.column));
    expect(find.byKey(KMediaCard.numberColumnKey), findsNWidgets(3));
    expect(find.byKey(KMediaCard.numberBadgeKey), findsNothing);
    // Covers: the album and the playlist only.
    expect(find.byType(KCover), findsNWidgets(2));
  });

  testWidgets('a row has one number: rank and number together are refused', (
    tester,
  ) async {
    expect(
      () => OnlineCardRow(
        card: _song('a', 'Perfect'),
        listKey: _list,
        rank: 1,
        number: 1,
      ),
      throwsAssertionError,
    );
  });

  testWidgets('a plugin that has lyrics adds no label to the title', (
    tester,
  ) async {
    await MenuRig().pump(
      tester,
      OnlineCardRow(
        card: _song('a', 'Perfect', lyrics: true),
        listKey: _list,
        number: 2,
        positionMax: 9,
      ),
    );
    final card = _cards(tester).single;
    expect(card.titleLabel, isNull);
    expect(card.position, 2);
    expect(card.ranked, isFalse);
    expect(find.text('Lyrics'), findsNothing);
  });

  group('lines', () {
    testWidgets('a track without artist shows artists[] joined', (
      tester,
    ) async {
      await MenuRig().pump(
        tester,
        const OnlineCardRow(
          card: OnlineCard(
            kind: OnlineCardKind.track,
            id: 'a',
            title: 'Perfect',
            artists: [
              CardRef(name: 'Ed Sheeran'),
              CardRef(name: 'Beyoncé'),
            ],
          ),
          listKey: _list,
        ),
      );
      expect(_cards(tester).single.line2, 'Ed Sheeran, Beyoncé');
    });

    testWidgets('a card with neither owner nor subtitle says kind · source', (
      tester,
    ) async {
      await MenuRig().pump(
        tester,
        const OnlineCardRow(
          card: OnlineCard(
            kind: OnlineCardKind.playlist,
            id: 'p',
            title: 'Chill',
          ),
          listKey: _list,
        ),
      );
      final card = _cards(tester).single;
      expect(card.line2, 'Playlist · Audius');
      expect(card.line3, isNull);
    });

    testWidgets('while the source name is unknown the kind stands alone', (
      tester,
    ) async {
      await MenuRig().pump(
        tester,
        ProviderScope(
          // The plugin list has not answered yet.
          overrides: [
            installedPluginProvider(sourceId)
                .overrideWithValue(const AsyncLoading()),
          ],
          child: const OnlineCardRow(
            card: OnlineCard(
              kind: OnlineCardKind.album,
              id: 'a',
              title: 'Divide',
            ),
            listKey: _list,
          ),
        ),
      );
      expect(_cards(tester).single.line2, 'Album');
    });

    testWidgets('the source name joins the kind when the plugin list answers, '
        'in the same row', (tester) async {
      await MenuRig().pump(
        tester,
        ProviderScope(
          overrides: [
            installedPluginProvider(sourceId)
                .overrideWith((ref) => ref.watch(_sourceGate)),
          ],
          child: const OnlineCardRow(
            card: OnlineCard(
              kind: OnlineCardKind.playlist,
              id: 'p',
              title: 'Chill',
            ),
            listKey: _list,
          ),
        ),
      );
      final row = tester.element(find.byType(OnlineCardRow));
      expect(_cards(tester).single.line2, 'Playlist');
      ProviderScope.containerOf(row)
          .read(_sourceGate.notifier)
          .resolve(audius());
      await tester.pump();
      // The same mounted row, not a new one.
      expect(tester.element(find.byType(OnlineCardRow)), same(row));
      expect(_cards(tester).single.line2, 'Playlist · Audius');
      expect(_cards(tester).single.line3, isNull);
    });

    testWidgets('empty strings count as missing', (tester) async {
      await MenuRig().pump(
        tester,
        const OnlineCardRow(
          card: OnlineCard(
            kind: OnlineCardKind.artist,
            id: 'ar',
            title: 'Ed Sheeran',
            artist: '',
            subtitle: '  ',
          ),
          listKey: _list,
        ),
      );
      expect(_cards(tester).single.line2, 'Artist · Audius');
    });
  });

  group('playing and paused', () {
    Future<void> pump(
      WidgetTester tester, {
      required bool playing,
      bool ranked = false,
      OnlineCard? card,
    }) async {
      await MenuRig().pump(
        tester,
        KRowNumberStyleScope(
          style: KRowNumberStyle.column,
          child: OnlineCardRow(
            card: card ?? _song('a', 'Perfect'),
            listKey: _list,
            rank: ranked ? 1 : null,
            positionMax: 1,
          ),
        ),
        extra: [
          isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
          isPlayingProvider.overrideWithValue(playing),
        ],
      );
      ProviderScope.containerOf(tester.element(find.byType(OnlineCardRow)))
          .read(playedIdsProvider(_list).notifier)
          .record({'a': const TrackId(7)});
      await tester.pump();
    }

    testWidgets('an album sharing the id of the playing song does not', (
      tester,
    ) async {
      await pump(
        tester,
        playing: true,
        card: _other(OnlineCardKind.album, 'a', 'After Hours'),
      );
      expect(_cards(tester).single.current, isFalse);
    });

    testWidgets('the current row plays', (tester) async {
      await pump(tester, playing: true, ranked: true);
      final card = _cards(tester).single;
      expect(card.current, isTrue);
      expect(card.playMark, KPlayMark.playing);
      expect(card.currentLabel, _en.libraryNowPlaying);
    });

    testWidgets('the current row is paused when playback is', (tester) async {
      await pump(tester, playing: false, ranked: true);
      final card = _cards(tester).single;
      expect(card.current, isTrue);
      expect(card.playMark, KPlayMark.paused);
    });

    testWidgets('a row that is not current is never paused', (tester) async {
      await MenuRig().pump(
        tester,
        OnlineCardRow(card: _song('a', 'Perfect'), listKey: _list),
        extra: [isPlayingProvider.overrideWithValue(false)],
      );
      final card = _cards(tester).single;
      expect(card.current, isFalse);
      expect(card.playMark, KPlayMark.playing);
    });
  });

  testWidgets('Alt+Enter opens the info of the focused song, not of the '
      'playing one', (tester) async {
    final rig = MenuRig();
    await rig.pump(
      tester,
      OnlineCardRow(card: _song('a', 'Perfect'), listKey: _list, onPlay: () {}),
      extra: [
        ...songInfoOverrides('Perfect'),
        isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
      ],
    );
    await pressAltEnterOn(tester, 'Perfect');
    expect(rig.writer.written, [
      ['a'],
    ]);
    expect(find.byType(SongInfoView), findsOneWidget);
  });

  group('the info of a row that is still loading', () {
    Future<(OverTabsRig, CountingWriter)> start(WidgetTester tester) async {
      final writer = CountingWriter()..gate = Completer<void>();
      final rig = await pumpOverTabs(
        tester,
        wide: true,
        overrides: [
          onlineTrackWriterProvider.overrideWithValue(writer),
          trackRowLoaderProvider.overrideWithValue(
            (ids) async => [
              TrackInfo(
                id: ids.first,
                title: 'Song 1',
                status: TrackAvailability.remote,
                relPath: '1',
              ),
            ],
          ),
          songDetailsProvider.overrideWith(
            (ref, id) => Stream<SongDetails?>.value(null),
          ),
        ],
      );
      await rig.go('/online');
      await rig.pushAlbum();
      await pressAltEnterOn(tester, song('1').title);
      expect(writer.written, [
        ['1'],
      ]);
      return (rig, writer);
    }

    Future<void> finish(WidgetTester tester, CountingWriter writer) async {
      writer.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(SongInfoView, skipOffstage: false), findsNothing);
    }

    testWidgets('changing tab while the song loads opens nothing', (
      tester,
    ) async {
      final (rig, writer) = await start(tester);
      await rig.leaveTab();
      await finish(tester, writer);
    });

    testWidgets('a dialog opened while the song loads keeps the info closed', (
      tester,
    ) async {
      final (_, writer) = await start(tester);
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(OnlineCardRow)),
          builder: (_) => const Dialog(child: Text('dialog')),
        ),
      );
      await tester.pumpAndSettle();
      await finish(tester, writer);
      expect(find.text('dialog'), findsOneWidget);
    });
  });
}
