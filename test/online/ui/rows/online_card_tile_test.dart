import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart'
    show SearchResults;
import 'package:hilody/src/online/ui/search/one_kind_slivers.dart';
import 'package:hilody/src/online/ui/rows/online_card_lines.dart';
import 'package:hilody/src/online/ui/rows/online_card_open.dart' show PlayCard;
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/rows/online_favorite_button.dart';
import 'package:hilody/src/online/ui/rows/shelf_cards.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../menus/menu_support.dart';
import '../online_ui_support.dart' show sourceId;

const _list = SearchListKey((installId: sourceId, query: 'q'));

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

const _track = OnlineCard(
  kind: OnlineCardKind.track,
  id: 'blinding-lights',
  title: 'Blinding Lights',
  artists: [CardRef(name: 'The Weeknd')],
  album: CardRef(name: 'After Hours'),
  duration: Duration(minutes: 3, seconds: 20),
);

const _album = OnlineCard(
  kind: OnlineCardKind.album,
  id: 'divide',
  title: 'Divide',
  artist: 'Ed Sheeran',
  subtitle: '2017',
);

const _playlist = OnlineCard(
  kind: OnlineCardKind.playlist,
  id: 'hits',
  title: "Today's Top Hits",
  subtitle: '50 songs',
);

const _artist = OnlineCard(
  kind: OnlineCardKind.artist,
  id: 'ed',
  title: 'Ed Sheeran',
);

/// A cell as tall as the grid or shelf would make it for [cards]; the tile
/// is told the same extent, as the call sites do.
Widget _cell(
  OnlineCard card,
  Iterable<OnlineCard> cards, {
  double width = 160,
  PlayCard? onPlay,
}) {
  final footer = onlineCardFooterExtent(TextScaler.noScaling, cards);
  return Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      height: width + footer,
      child: OnlineCardTile(
        card: card,
        listKey: _list,
        onPlay: onPlay,
        cellFooterExtent: footer,
      ),
    ),
  );
}

KGridCard _grid(WidgetTester tester) =>
    tester.widget<KGridCard>(find.byType(KGridCard));

void main() {
  testWidgets('a track card is filled: artists[] line, album • length, heart', (
    tester,
  ) async {
    await MenuRig().pump(tester, _cell(_track, [_track]));
    final card = _grid(tester);
    expect(card.filled, isTrue);
    expect(card.circle, isFalse);
    expect(card.title, 'Blinding Lights');
    expect(card.subtitle, 'The Weeknd');
    expect(card.detail, 'After Hours • 3:20');
    expect(card.current, isFalse);
    expect(card.coverBadge, isA<OnlineFavoriteButton>());
    expect(
      tester.widget<KCover>(find.byType(KCover)).radius,
      KGridCard.filledCoverRadius,
    );
  });

  testWidgets('a track card without data keeps its lines and height', (
    tester,
  ) async {
    const bare = OnlineCard(
      kind: OnlineCardKind.track,
      id: 'x',
      title: 'Starboy',
    );
    await MenuRig().pump(tester, _cell(bare, [bare]));
    final card = _grid(tester);
    expect(card.subtitle, _en.libraryInfoUnknownArtist);
    // A detail line of nothing: the card is as tall as any other track card.
    expect(card.detail, '');
  });

  testWidgets('an album card is filled, line 2 is the artist, no detail', (
    tester,
  ) async {
    await MenuRig().pump(tester, _cell(_album, [_album]));
    final card = _grid(tester);
    expect(card.filled, isTrue);
    expect(card.subtitle, 'Ed Sheeran');
    expect(card.detail, isNull);
    expect(card.coverBadge, isNull);
    expect(
      tester.widget<KCover>(find.byType(KCover)).radius,
      KGridCard.filledCoverRadius,
    );
  });

  testWidgets('a playlist card is plain with a 14 dp cover; the subtitle is '
      'line 2 when it has no owner', (tester) async {
    await MenuRig().pump(tester, _cell(_playlist, [_playlist]));
    final card = _grid(tester);
    expect(card.filled, isFalse);
    expect(card.circle, isFalse);
    expect(card.subtitle, '50 songs');
    expect(
      tester.widget<KCover>(find.byType(KCover)).radius,
      BorderRadius.circular(14),
    );
  });

  testWidgets('a playlist with neither owner nor subtitle says kind · source', (
    tester,
  ) async {
    const bare = OnlineCard(
      kind: OnlineCardKind.playlist,
      id: 'p',
      title: 'Chill',
    );
    await MenuRig().pump(tester, _cell(bare, [bare]));
    expect(_grid(tester).subtitle, 'Playlist · Audius');
  });

  testWidgets('an artist card is plain and round', (tester) async {
    await MenuRig().pump(tester, _cell(_artist, [_artist]));
    final card = _grid(tester);
    expect(card.filled, isFalse);
    expect(card.circle, isTrue);
    expect(card.subtitle, 'Artist · Audius');
    expect(tester.widget<KCover>(find.byType(KCover)).circle, isTrue);
  });

  testWidgets('a tap on a track card plays it; the heart does not', (
    tester,
  ) async {
    final played = <String>[];
    final rig = MenuRig();
    await rig.pump(
      tester,
      _cell(_track, [_track], onPlay: (c) => played.add(c.id)),
    );
    await tester.tap(find.text('Blinding Lights'));
    expect(played, ['blinding-lights']);
    played.clear();
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    await tester.pump();
    expect(played, isEmpty);
    expect(rig.writer.written, [
      [_track.id],
    ]);
    expect(rig.favorites.calls, hasLength(1));
    expect(rig.favorites.calls.single.$1, [rig.writer.idOf(_track.id)]);
    expect(rig.favorites.calls.single.$2, isTrue);
  });

  testWidgets('a long press on a track card opens its song menu', (
    tester,
  ) async {
    await MenuRig().pump(tester, _cell(_track, [_track]));
    await tester.longPress(find.text('Blinding Lights'));
    await settleMenu(tester);
    expect(byMenuAction(_en.libraryMenuPlayNext), findsOneWidget);
    expect(find.text(_en.libraryMenuBarNext), findsOneWidget);
  });

  testWidgets('the empty strip under a shorter card does nothing', (
    tester,
  ) async {
    var played = 0;
    final cards = [_track, _album];
    final footer = onlineCardFooterExtent(TextScaler.noScaling, cards);
    final own = onlineCardFooterExtent(TextScaler.noScaling, [_album]);
    await MenuRig().pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 160,
          height: 160 + footer,
          child: OnlineCardTile(
            card: _album,
            listKey: _list,
            onPlay: (_) => played++,
            cellFooterExtent: footer,
          ),
        ),
      ),
    );
    final card = tester.getRect(find.byType(KGridCard));
    // Tap and long press just below the card, inside the cell.
    final below = Offset(card.center.dx, card.bottom + 4);
    expect(own, lessThan(footer));
    await tester.tapAt(below);
    await tester.longPressAt(below);
    await settleMenu(tester);
    expect(played, 0);
    expect(find.text(_en.libraryPlay), findsNothing);
  });

  group('the playing look', () {
    Future<void> pumpPlaying(
      WidgetTester tester, {
      required bool playing,
    }) async {
      await MenuRig().pump(
        tester,
        _cell(_track, [_track]),
        extra: [
          isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
          isPlayingProvider.overrideWithValue(playing),
        ],
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(OnlineCardTile)),
      );
      container.read(playedIdsProvider(_list).notifier).record({
        _track.id: const TrackId(7),
      });
      await tester.pump();
    }

    testWidgets('the card is current and its cover shows the playing mark', (
      tester,
    ) async {
      await pumpPlaying(tester, playing: true);
      final card = _grid(tester);
      expect(card.current, isTrue);
      expect(card.currentLabel, _en.libraryNowPlaying);
      expect(
        tester.widget<KPlayingOverlay>(find.byType(KPlayingOverlay)).mark,
        KPlayMark.playing,
      );
    });

    testWidgets('paused: the same card shows the paused mark', (tester) async {
      await pumpPlaying(tester, playing: false);
      expect(_grid(tester).current, isTrue);
      expect(
        tester.widget<KPlayingOverlay>(find.byType(KPlayingOverlay)).mark,
        KPlayMark.paused,
      );
    });

    testWidgets('a card that was not played from this list is not current', (
      tester,
    ) async {
      await MenuRig().pump(
        tester,
        _cell(_track, [_track]),
        extra: [
          isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
        ],
      );
      expect(_grid(tester).current, isFalse);
      expect(find.byType(KPlayingOverlay), findsNothing);
    });
  });

  group('mixed kinds in one grid or shelf', () {
    final cards = [_track, _album, _playlist, _artist];

    for (final scale in [1.0, 2.0]) {
      testWidgets('a grid keeps each card at its own height, top-aligned, at '
          '${(scale * 100).round()} % text', (tester) async {
        await MenuRig().pump(
          tester,
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: Builder(
                builder: (context) => CustomScrollView(
                  slivers: [
                    ...oneKindSlivers(
                      context,
                      SearchResults(
                        sections: [
                          PageSection(layout: SectionLayout.list, cards: cards),
                        ],
                        rowsLoaded: cards.length,
                        grid: true,
                      ),
                      listKey: _list,
                      onPlay: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
          width: 900,
        );
        expect(tester.takeException(), isNull);
        final scaler = TextScaler.linear(scale);
        final tiles = find.byType(KGridCard);
        expect(tiles, findsNWidgets(4));
        final sizes = [for (var i = 0; i < 4; i++) tester.getSize(tiles.at(i))];
        double extent(OnlineCard c) => onlineCardFooterExtent(scaler, [c]);
        for (var i = 0; i < 4; i++) {
          // Its own height: a filled card is not stretched to the tallest.
          expect(
            sizes[i].height,
            closeTo(sizes[i].width + extent(cards[i]), 0.01),
            reason: cards[i].kind.name,
          );
        }
        expect(sizes[0].height, greaterThan(sizes[1].height));
        expect(sizes[1].height, greaterThan(sizes[2].height));
        expect(
          {for (var i = 0; i < 4; i++) tester.getTopLeft(tiles.at(i)).dy},
          hasLength(1),
          reason: 'one row, every card starts at the top of its cell',
        );
      });
    }

    testWidgets('a shelf is as tall as its tallest kind, at 200 % text', (
      tester,
    ) async {
      const scaler = TextScaler.linear(2);
      await MenuRig().pump(
        tester,
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: scaler),
            child: Builder(
              // Under the scaled MediaQuery, as the real shelf is.
              builder: (context) => CustomScrollView(
                slivers: shelfSlivers(
                  context,
                  PageSection(
                    title: 'Mixed',
                    layout: SectionLayout.shelf,
                    cards: cards,
                  ),
                  listKey: _list,
                  page: null,
                ),
              ),
            ),
          ),
        ),
        width: 1000,
      );
      expect(tester.takeException(), isNull);
      final tiles = find.byType(KGridCard);
      expect(tiles, findsNWidgets(4));
      final track = tester.getSize(tiles.at(0));
      final plain = tester.getSize(tiles.at(2));
      expect(
        track.height - track.width,
        closeTo(onlineCardFooterExtent(scaler, [_track]), 0.01),
      );
      expect(
        plain.height - plain.width,
        closeTo(onlineCardFooterExtent(scaler, [_playlist]), 0.01),
      );
      expect(track.height, greaterThan(plain.height));
    });
  });

  for (final (card, opens) in [(_track, true), (_album, false)]) {
    testWidgets('Alt+Enter on a ${card.kind.name} card of a shelf', (
      tester,
    ) async {
      final rig = MenuRig();
      await rig.pump(
        tester,
        _cell(card, [card], onPlay: (_) {}),
        extra: songInfoOverrides(card.title),
      );
      await pressAltEnterOn(tester, card.title);
      expect(rig.writer.written, [
        if (opens) [card.id],
      ]);
      expect(find.byType(SongInfoView), opens ? findsOneWidget : findsNothing);
    });
  }
}
