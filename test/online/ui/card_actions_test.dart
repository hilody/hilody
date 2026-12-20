import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/rows/online_section.dart';
import 'package:hilody/src/online/ui/source/flat_tab.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import 'menus/menu_support.dart';
import 'online_ui_support.dart' show sourceId;
import 'results_test_support.dart' show FakePlay, song;

/// One card on every layout a card can be drawn in: the effect of a tap and
/// of a long press is the same rule (`OnlineCardActions`) on all of them.
enum _Layout { list, shelf, top, grid }

enum _Menu { song, card, none }

const _listKey = SearchListKey((installId: sourceId, query: 'q'));
const _all = OnlineCapabilities(album: true, artist: true, playlist: true);

OnlineCard _card(OnlineCardKind kind, String id, String title) =>
    OnlineCard(kind: kind, id: id, title: title);

final _track = song('t1', 'Blinding Lights');
final _album = _card(OnlineCardKind.album, 'al1', 'After Hours');
final _artist = _card(OnlineCardKind.artist, 'ar1', 'Dua Lipa');
final _playlist = _card(OnlineCardKind.playlist, 'pl1', "Today's Top Hits");
final _badId = _card(OnlineCardKind.album, '', 'Broken Card');

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

/// What a pump left behind: the cards the page's own play callback got, and
/// the play requests that reached the player.
class _Rig {
  final MenuRig menu;
  final play = FakePlay();
  final taps = <String>[];

  _Rig(OnlineCapabilities caps) : menu = MenuRig(capabilities: caps);

  List<Widget> _slivers(BuildContext context, _Layout layout, OnlineCard c) {
    void onPlay(OnlineCard card) => taps.add(card.id);
    switch (layout) {
      case _Layout.list:
        return onlineSectionSlivers(
          context,
          PageSection(layout: SectionLayout.list, cards: [c]),
          listKey: _listKey,
          page: null,
          onPlay: onPlay,
        );
      case _Layout.top:
        return onlineSectionSlivers(
          context,
          PageSection(layout: SectionLayout.top, cards: [c]),
          listKey: _listKey,
          page: null,
          onPlay: onPlay,
        );
      case _Layout.shelf:
        // Neighbours on both sides: a track plays the shelf's tracks.
        return onlineSectionSlivers(
          context,
          PageSection(
            title: 'Shelf',
            layout: SectionLayout.shelf,
            cards: [song('t0', 'Save Your Tears'), c, song('t2', 'Starboy')],
          ),
          listKey: _listKey,
          page: null,
          onPlay: onPlay,
        );
      case _Layout.grid:
        final flat = TabFlat([c]);
        return flatTabSlivers(
          context,
          TabLoaded(content: flat, rowsLoaded: 1),
          flat,
          listKey: _listKey,
          installId: sourceId,
          sourceName: 'Audius',
          onPlay: onPlay,
          onPlayAll: () {},
          onShuffle: () {},
          onRetry: () {},
        );
    }
  }

  Future<void> pump(WidgetTester tester, _Layout layout, OnlineCard c) =>
      menu.pump(
        tester,
        Builder(
          builder: (context) =>
              CustomScrollView(slivers: _slivers(context, layout, c)),
        ),
        extra: [onlinePlayActionProvider.overrideWithValue(play)],
        routes: [
          GoRoute(
            path: '/online/source/:installId/playlist/:id',
            builder: (_, s) => Text('playlist page ${s.pathParameters['id']}'),
          ),
        ],
      );
}

({String? page, List<String> queue, int tapped, List<String> taps}) _tapped(
  _Rig rig,
  WidgetTester tester,
) {
  String? page;
  for (final p in ['album page al1', 'artist page ar1', 'playlist page pl1']) {
    if (find.text(p).evaluate().isNotEmpty) page = p;
  }
  final call = rig.play.calls.firstOrNull;
  return (
    page: page,
    queue: [for (final c in call?.cards ?? const <OnlineCard>[]) c.id],
    tapped: call?.tapped ?? -1,
    taps: List.of(rig.taps),
  );
}

_Menu _menuShown() {
  if (find.text(_en.libraryShuffle).evaluate().isNotEmpty) return _Menu.card;
  if (byMenuAction(_en.libraryMenuAddToPlaylist).evaluate().isNotEmpty) {
    return _Menu.song;
  }
  return _Menu.none;
}

void main() {
  // (card, plugin capabilities, page its tap opens, menu its long press shows)
  final cases = <(String, OnlineCard, OnlineCapabilities, String?, _Menu)>[
    ('track', _track, _all, null, _Menu.song),
    ('album', _album, _all, 'album page al1', _Menu.card),
    ('artist', _artist, _all, 'artist page ar1', _Menu.card),
    ('playlist', _playlist, _all, 'playlist page pl1', _Menu.card),
    (
      'album without the script',
      _album,
      const OnlineCapabilities(),
      null,
      _Menu.none,
    ),
    (
      'playlist without the script',
      _playlist,
      const OnlineCapabilities(album: true, artist: true),
      null,
      _Menu.none,
    ),
    ('album with a refused id', _badId, _all, null, _Menu.none),
  ];

  for (final layout in _Layout.values) {
    group('on a ${layout.name}', () {
      for (final (name, card, caps, page, menu) in cases) {
        testWidgets('$name: tap', (tester) async {
          final rig = _Rig(caps);
          await rig.pump(tester, layout, card);
          await tester.tap(find.text(card.title));
          await tester.pumpAndSettle();
          final r = _tapped(rig, tester);
          expect(r.page, page, reason: 'page opened');
          if (card.kind != OnlineCardKind.track) {
            expect(r.queue, isEmpty);
            expect(r.taps, isEmpty);
          } else if (layout == _Layout.shelf) {
            // The shelf's own tracks, from the tapped one.
            expect(r.queue, ['t0', 't1', 't2']);
            expect(r.tapped, 1);
            expect(r.taps, isEmpty);
          } else {
            // The page's queue is its caller's: the card is handed over.
            expect(r.taps, ['t1']);
            expect(r.queue, isEmpty);
          }
        });

        testWidgets('$name: long press', (tester) async {
          final rig = _Rig(caps);
          await rig.pump(tester, layout, card);
          await tester.longPress(find.text(card.title));
          await settleMenu(tester);
          expect(_menuShown(), menu);
          // Opening a menu plays and writes nothing.
          expect(rig.play.calls, isEmpty);
          expect(rig.taps, isEmpty);
        });
      }
    });
  }
}
