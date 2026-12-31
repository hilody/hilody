import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/library/domain/history/history_models.dart';
import 'package:hilody/src/library/domain/history/history_ranges.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/state/playlists/playlist_providers.dart';
import 'package:hilody/src/library/ui/history/history_locations.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/most_played/most_played_hero.dart';
import 'package:hilody/src/library/ui/most_played/most_played_menus.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../../history/state/fake_history_store.dart';
import '../menus/menu_fixtures.dart' show rowIds, rowOf;
import '../menus/favorite_store_fake.dart';
import '../menus/menu_pump.dart';
import 'most_played_harness.dart';

final _l10n = AppLocalizationsEn();
final _today = DateTime(2026, 11, 20);

MenuSpec _menu({
  required List<TopEntry> entries,
  MostPlayedRange range = const MostPlayedRange(),
  bool stale = false,
}) => buildMostPlayedMenu(
  _l10n,
  data: topList(entries),
  range: range,
  today: _today,
  stale: stale,
);

/// The ⋮ button of the row titled [title].
Finder _rowMenuButton(WidgetTester tester, String title) => find.descendant(
  of: find.ancestor(of: find.text(title), matching: find.byType(KMediaCard)),
  matching: byIconButton(mostPlayedL10n(tester).libraryMenuMore),
);

Future<void> _openPageMenu(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(MostPlayedHero),
      matching: byIconButton(mostPlayedL10n(tester).libraryMenuMore),
    ),
  );
  await pumpMenu(tester);
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  group('the menu', () {
    final entries = [
      topEntry(1),
      topEntry(
        2,
        track: info(2, title: 'Gone', status: TrackAvailability.missing),
      ),
      topEntry(3),
    ];

    test('rows in their groups, named after the range', () {
      final spec = _menu(entries: entries);
      expect(rowIds(spec.groups), [MenuItemId.playlistExportM3u]);
      expect(spec.tiles, <MenuItemId>[.play, .shuffle, .playlist]);
      expect(spec.tileRows.map((r) => r.id), spec.tiles);
      expect(spec.actionBar!.favoriteIds, isEmpty);
      expect(spec.actionBar!.favoriteAction, isA<RunAction>());
      expect(spec.header.title, 'Most played');
      expect(spec.header.subtitle, '30 days');
      expect(spec.header.note, '22/10 – 20/11/2026');
      expect(spec.tileRows[0].title, 'Play (by rank)');
      expect(spec.tileRows[1].title, 'Shuffle');
      expect(spec.actionBar!.favoriteDisabledReason, isNull);
      for (final id in [
        MenuItemId.play,
        MenuItemId.shuffle,
        MenuItemId.playlist,

        MenuItemId.playlistExportM3u,
      ]) {
        expect(
          (id == MenuItemId.playlistExportM3u
                  ? rowOf(spec, id)
                  : spec.tileRows.singleWhere((r) => r.id == id))
              .enabled,
          isTrue,
          reason: '$id',
        );
      }
    });

    test('empty list or a reload: every row is off', () {
      for (final spec in [
        _menu(entries: const []),
        _menu(entries: entries, stale: true),
      ]) {
        expect(
          spec.actionBar!.favoriteDisabledReason,
          _l10n.libraryNothingToPlay,
        );
        expect(spec.tileRows, hasLength(3));
        expect(
          spec.tileRows.map((r) => r.subtitle),
          List.filled(3, _l10n.libraryNothingToPlay),
        );
        for (final g in [...spec.groups, spec.tileRows]) {
          for (final row in g) {
            expect(row.enabled, isFalse, reason: '${row.id}');
          }
        }
      }
    });

    test('only missing songs: nothing plays, the export still works', () {
      final spec = _menu(
        entries: [
          topEntry(1, track: info(1, status: TrackAvailability.missing)),
        ],
      );
      for (final row in [...spec.groups.expand((g) => g), ...spec.tileRows]) {
        expect(
          row.enabled,
          row.id == MenuItemId.playlistExportM3u,
          reason: '${row.id}',
        );
      }
    });

    test('the export lists every song by rank, missing ones included', () {
      final ids = mostPlayedExportTracks([
        topEntry(3),
        topEntry(
          2,
          track: info(2, title: 'Gone', status: TrackAvailability.missing),
        ),
        topEntry(1),
      ]);
      expect([for (final t in ids) t.value], [1, 2, 3]);
    });
  });

  group('on the page', () {
    testWidgets('already favorited songs keep an add-only heart', (t) async {
      final store = FavoriteStoreFake(skipped: 2);
      final ids = {TrackId(1), TrackId(2)};
      await pumpMostPlayed(
        t,
        top: topList([topEntry(1), topEntry(2)]),
        overrides: [
          playlistStoreProvider.overrideWithValue(store),
          favoriteTrackIdsProvider.overrideWith((_) => Stream.value(ids)),
        ],
      );
      await _openPageMenu(t);
      final words = mostPlayedL10n(t);
      final heart = bySheetIconButton(words.libraryMenuFavoriteAll);
      expect(heart, findsOneWidget);
      expect(
        bySheetIconButton(words.libraryMenuBarUnfavoriteAll),
        findsNothing,
      );
      await t.tap(heart);
      await pumpMenu(t);
      expect(store.tracks.single, orderedEquals(ids));
      expect(store.targets.single, [PlaylistUids.favorites]);
      expect(heart, findsNothing);
    });
    testWidgets('the hero ⋮ opens the menu in a sheet with every row', (
      tester,
    ) async {
      await pumpMostPlayed(tester, top: topList([topEntry(1), topEntry(2)]));
      await _openPageMenu(tester);
      for (final label in [
        'Phát (theo thứ hạng)',
        'Phát ngẫu nhiên',
        'Thêm vào playlist…',
      ]) {
        expect(byMenuAction(label), findsOneWidget, reason: label);
      }
      expect(bySheetIconButton('Thêm tất cả vào Yêu thích'), findsOneWidget);
      expect(find.text('Xuất M3U…'), findsOneWidget);
      expect(find.text('Phát tất cả'), findsNothing);
      expect(find.textContaining('đường dẫn tương đối'), findsNothing);
    });

    testWidgets('Phát plays in rank order without the missing songs; '
        'Phát ngẫu nhiên shuffles', (tester) async {
      final h = await pumpMostPlayed(
        tester,
        top: topList([
          topEntry(1),
          topEntry(
            2,
            track: info(2, title: 'Gone', status: TrackAvailability.missing),
          ),
          topEntry(3),
        ]),
      );
      await _openPageMenu(tester);
      await tester.tap(byMenuAction('Phát (theo thứ hạng)'));
      await pumpMenu(tester);
      var call = h.playback.calls.single as PlayTracksCall;
      expect(call.tracks.map((t) => t.value), [1, 3]);
      expect(call.shuffle, isFalse);
      expect(call.context.kind, PlayContextKind.mostPlayed);

      await _openPageMenu(tester);
      await tester.tap(byMenuAction('Phát ngẫu nhiên'));
      await pumpMenu(tester);
      call = h.playback.calls.last as PlayTracksCall;
      expect(call.shuffle, isTrue);
      expect(h.playback.calls, hasLength(2));
    });

    testWidgets('the hero Play does the same', (tester) async {
      final h = await pumpMostPlayed(
        tester,
        top: topList([topEntry(1), topEntry(2)]),
      );
      await tester.tap(find.text('Phát'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      final call = h.playback.calls.single as PlayTracksCall;
      expect(call.tracks.map((t) => t.value), [1, 2]);
    });

    testWidgets('Thêm vào playlist… offers the songs under the range name', (
      tester,
    ) async {
      await pumpMostPlayed(tester, top: topList([topEntry(1), topEntry(2)]));
      await _openPageMenu(tester);
      await tester.tap(byMenuAction('Thêm vào playlist…'));
      await pumpMenu(tester);
      expect(find.textContaining('Nghe nhiều nhất · 30 ngày'), findsOneWidget);
    });

    testWidgets('Thêm tất cả vào Yêu thích adds them in one write and says '
        'how many were added and skipped', (tester) async {
      final store = FavoriteStoreFake(added: 2, skipped: 1);
      await pumpMostPlayed(
        tester,
        top: topList([topEntry(1), topEntry(2), topEntry(3)]),
        overrides: [playlistStoreProvider.overrideWithValue(store)],
      );
      await _openPageMenu(tester);
      await tester.tap(bySheetIconButton('Thêm tất cả vào Yêu thích'));
      await pumpMenu(tester);
      expect(store.tracks.single.map((t) => t.value), [1, 2, 3]);
      expect(store.targets.single, [PlaylistUids.favorites]);
      expect(
        find.text('Đã thêm 2 bài vào Yêu thích, bỏ qua 1'),
        findsOneWidget,
      );
    });

    testWidgets('a failed favourite write says so', (tester) async {
      final store = FavoriteStoreFake()..error = StateError('db');
      await pumpMostPlayed(
        tester,
        top: topList([topEntry(1)]),
        overrides: [playlistStoreProvider.overrideWithValue(store)],
      );
      await _openPageMenu(tester);
      await tester.tap(bySheetIconButton('Thêm tất cả vào Yêu thích'));
      await pumpMenu(tester);
      expect(
        find.text(mostPlayedL10n(tester).libraryFavoriteFailed),
        findsOneWidget,
      );
    });

    testWidgets('a row adds the song\'s history to the song menu and has no '
        'Delete key removal', (tester) async {
      await pumpMostPlayed(tester, top: topList([topEntry(7)]));
      final tile = tester.widget<SongTile>(find.byType(SongTile));
      expect([for (final r in tile.menuExtras) r.title], ['Lịch sử bài này']);
      // Its own id picks the Most played layout of the song menu.
      expect(tile.menuExtras.single.id, MenuItemId.songHistory);
      expect(
        tile.menuExtras.single.action,
        MenuAction.go(HistoryLocations.mostPlayedTrack(7)),
      );
      expect(tile.onDelete, isNull);
      expect(tile.onMenu, isNull);
    });

    testWidgets('a missing row\'s ⋮ holds only the song\'s history', (
      tester,
    ) async {
      await pumpMostPlayed(
        tester,
        width: 1400,
        top: topList([
          topEntry(
            1,
            track: info(
              1,
              title: 'Gone',
              artist: 'Miles',
              status: TrackAvailability.missing,
            ),
          ),
        ]),
      );
      await tester.tap(_rowMenuButton(tester, 'Gone'));
      await pumpMenu(tester);
      final header = tester
          .widget<MenuHeaderView>(find.byType(MenuHeaderView))
          .header;
      expect(header.subtitle, 'Miles');
      expect(header.note, mostPlayedL10n(tester).historyMenuMissing);
      expect(find.text('Lịch sử bài này'), findsOneWidget);
      expect(byMenuAction('Thêm vào playlist…'), findsNothing);
    });
  });
}
