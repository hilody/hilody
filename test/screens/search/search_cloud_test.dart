import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/collections/album_tile.dart';
import 'package:hilody/src/online/state/results/search_place_setting.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/online/ui/cloud/library/detail/cloud_album_page.dart';
import 'package:hilody/src/online/state/results/search_scope.dart';
import 'package:hilody/src/library/ui/covers/source_mark.dart';
import 'package:hilody/src/library/state/cloud/browse/viewed_cloud_account.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/online/state/results/everywhere_provider.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_cover.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_song_row.dart';
import 'package:hilody/src/online/ui/cloud/library/library_card_grid.dart';
import 'package:hilody/src/online/ui/results/search_place_button.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/testing.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../database/support/test_db.dart';
import '../../lyrics/support/fake_plugin_runner.dart';
import '../../support/bottom_bar_finders.dart';
import '../../support/cloud_account_search_support.dart';
import '../../support/icon_button_finders.dart';
import '../settings/ai/ai_skills_host.dart' show loadAppFont;
import 'search_source_support.dart';
import 'search_test_support.dart';

late FakePluginRunner _runner;

Finder _tileOf(Type type, String uid) => find.byWidgetPredicate(
  (w) =>
      w.runtimeType == type &&
      (w is CloudAlbumTile && w.account.uid == uid ||
          w is CloudArtistTile && w.account.uid == uid),
);

/// The Search screen with no plugin and the cloud accounts of [answers].
Future<SearchHost> _pump(
  WidgetTester tester,
  Map<
    String,
    Future<Result<CloudLibrarySearchResult, SourceError>> Function(
      String? token,
    )
  >
  answers, {
  bool unlocked = true,
  String place = 'all',
  Map<String, Object> stored = const {},
  Set<String> playing = const {},
  Set<String>? needsLogin,
  void Function(String uid, CancelToken cancel)? onAsk,
}) async {
  final settings = await storedPlace(place);
  for (final MapEntry(:key, :value) in stored.entries) {
    await settings.write(key, value);
  }
  final (h, runner) = await pumpSourceSearch(
    tester,
    settings: settings,
    overrides: [
      cloudSearchUnlockedOverride(ValueNotifier(unlocked)),
      ...cloudSearchOverrides(
        withRegistry: false,
        needsLogin: needsLogin,
        accounts: () =>
            Stream.value([for (final uid in answers.keys) cloudAccount(uid)]),
        adapter: (uid) => FakeCloudBrowse(
          onLibrarySearch: (_, token, cancel) {
            onAsk?.call(uid, cancel);
            return answers[uid]!(token);
          },
          onAlbum: (id, _) async => Ok(
            CloudAlbumDetail(
              album: CloudAlbumCard(accountUid: uid, id: id, title: 'Album'),
              songs: [
                CloudSongItem(
                  accountUid: uid,
                  locator: '$uid-track',
                  relPath: '$uid-track',
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
  // Every part of the list is built.
  tester.view.physicalSize = const Size(412, 2000);
  h.container.read(testPlaying.notifier).set({
    for (final id in playing) id: id == youtube ? 'YouTube' : 'Audius',
  });
  _runner = runner;
  await tester.pumpAndSettle();
  return h;
}

/// Frames of a page change while a spinner keeps turning.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

Future<void> _send(SearchHost h) async {
  await h.type('song');
  await h.tester.testTextInput.receiveAction(TextInputAction.search);
  await h.tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFont);

  testWidgets('with only the Free streaming limit the screen knows no cloud, '
      'also when one was the chosen place', (tester) async {
    var asks = 0;
    final h = await _pump(
      tester,
      {
        'c': (_) async {
          asks++;
          return libraryAnswer('c', ['1']);
        },
      },
      unlocked: false,
      place: 'cloud:c',
    );
    expect(find.byType(SearchPlaceButton), findsNothing);
    await _send(h);
    expect(find.byType(SongTile), findsWidgets);
    expect(find.byType(CloudSongRow), findsNothing);
    expect(asks, 0);
    await h.end();
  });

  testWidgets('cloud accounts alone give the button, rows, cards and failure '
      'lines', (tester) async {
    final h = await _pump(tester, {
      'c': (_) async => libraryAnswer('c', ['Cloud Song']),
      'd': (_) async => const Err(SourceError(SourceErrorKind.authFailed)),
      'e': (_) async => const Err(SourceError(SourceErrorKind.unreachable)),
    });
    expect(byIconButton('Nơi tìm: Tất cả'), findsOneWidget);
    await _send(h);

    // Several places: the cover carries the source, and the account's name is
    // told to a screen reader and leads the line of an artist.
    final row = find.byType(CloudSongRow);
    expect(
      find.descendant(of: row, matching: find.byType(SourceCornerBadge)),
      findsOneWidget,
    );
    expect(
      tester
          .widget<KMediaCard>(
            find.descendant(of: row, matching: find.byType(KMediaCard)),
          )
          .semanticsNote,
      'Nguồn: c',
    );
    expect(
      find.descendant(
        of: find.byType(CloudAlbumTile),
        matching: find.byType(SourceCornerBadge),
      ),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp('^c · ')), findsOneWidget);

    expect(
      tester.widget<CloudSongRow>(find.byType(CloudSongRow)).anyAccount,
      isTrue,
    );
    expect(find.text('Cần đăng nhập lại'), findsOneWidget);
    // A failed line carries the account's own mark.
    expect(
      find.byWidgetPredicate((w) => w is SourceMark && w.id == 'd'),
      findsOneWidget,
    );
    expect(byIconButton('Thử lại d'), findsNothing);
    expect(find.text('Không trả lời'), findsOneWidget);
    expect(byIconButton('Thử lại e'), findsOneWidget);

    final album = find.byType(CloudAlbumTile);
    expect(
      tester
          .widget<KGridCard>(
            find.descendant(of: album, matching: find.byType(KGridCard)),
          )
          .onMenu,
      isNull,
    );
    for (final tile in [album, find.byType(CloudArtistTile)]) {
      expect(
        tester
            .widget<CloudCover>(
              find.descendant(of: tile, matching: find.byType(CloudCover)),
            )
            .anyAccount,
        isTrue,
      );
    }
    await h.end();
  });

  for (final (kind, line, retries) in [
    (SourceErrorKind.unreachable, 'Không kết nối được c.', true),
    (SourceErrorKind.authFailed, 'c: Cần đăng nhập lại', false),
    (
      SourceErrorKind.rateLimited,
      'c: Máy chủ báo quá nhiều yêu cầu (429)',
      true,
    ),
    (SourceErrorKind.notThisProtocol, 'c trả về dữ liệu không đọc được', true),
  ]) {
    testWidgets(
      'a next page failed by ${kind.name} is a strip under the list',
      (tester) async {
        var failing = true;
        final h = await _pump(tester, {
          'c': (token) async => token == null
              ? libraryAnswer('c', ['1'], next: 'n')
              : failing
              ? Err(SourceError(kind))
              : libraryAnswer('c', ['Second page']),
        });
        await _send(h);
        await tester.tap(find.widgetWithText(KChip, 'Bài hát'));
        await tester.pumpAndSettle();
        h.container
            .read(everywhereProvider('song').notifier)
            .loadMore(scrolled: true);
        await tester.pumpAndSettle();
        expect(find.text(line), findsOneWidget);

        if (!retries) {
          expect(find.text('Thử lại'), findsNothing);
        } else {
          failing = false;
          await tester.tap(find.text('Thử lại'));
          await tester.pumpAndSettle();
          expect(find.text(line), findsNothing);
          expect(find.text('Second page'), findsOneWidget);
        }
        await h.end();
      },
    );
  }

  testWidgets('one account: nothing is sent while typing, only it is asked and '
      'nothing is marked', (tester) async {
    final asked = <String>[];
    Future<Result<CloudLibrarySearchResult, SourceError>> answer(String uid) {
      asked.add(uid);
      return Future.value(libraryAnswer(uid, ['$uid song']));
    }

    final h = await _pump(
      tester,
      {'c': (_) => answer('c'), 'd': (_) => answer('d')},
      place: 'cloud:d',
      playing: {youtube},
    );
    expect(byIconButton('Nơi tìm: d'), findsOneWidget);
    await h.type('song');
    expect(find.text('Tìm “song” trên d'), findsOneWidget);
    expect(find.byType(SongTile), findsNothing);
    expect(asked, isEmpty);

    await _send(h);
    expect(asked, ['d']);
    expect(_runner.calls, isEmpty);
    expect(find.byType(CloudSongRow), findsOneWidget);
    expect(find.byType(SongTile), findsNothing);
    expect(find.byType(SourceCornerBadge), findsNothing);
    expect(find.textContaining(RegExp('^d · ')), findsNothing);
    expect(
      tester.widget<KChip>(find.widgetWithText(KChip, 'Playlist')).enabled,
      isFalse,
    );
    expect(find.text('Đã ghim'), findsNothing);
    await h.end();
  });

  testWidgets('one account that finds nothing names itself', (tester) async {
    final h = await _pump(tester, {
      'd': (_) async => const Ok(
        CloudLibrarySearchResult(
          songs: BrowsePage(items: []),
          albums: BrowsePage(items: []),
          artists: BrowsePage(items: []),
        ),
      ),
    }, place: 'cloud:d');
    await _send(h);
    expect(find.text('Không tìm thấy “song” trên d.'), findsOneWidget);
    await h.end();
  });

  for (final (kind, line, retries) in [
    (SourceErrorKind.unreachable, 'Không trả lời', true),
    (SourceErrorKind.protocol, 'd trả về dữ liệu không đọc được', true),
    (SourceErrorKind.rateLimited, 'Máy chủ báo quá nhiều yêu cầu (429)', true),
    (SourceErrorKind.authFailed, 'Cần đăng nhập lại', false),
  ]) {
    testWidgets('one account failed by ${kind.name} is its line alone', (
      tester,
    ) async {
      final h = await _pump(tester, {
        'd': (_) async => Err(SourceError(kind)),
      }, place: 'cloud:d');
      await _send(h);
      expect(find.text(line), findsOneWidget);
      expect(
        byIconButton('Thử lại d'),
        retries ? findsOneWidget : findsNothing,
      );
      expect(find.text('Không có kết quả nào.'), findsNothing);
      // Nothing to narrow.
      expect(find.byType(KChip), findsNothing);

      // Its line stays also where every place hides the failed ones.
      expect(find.text('Có kết quả'), findsNothing);
      await h.container.read(searchOnlyResultsProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.text(line), findsOneWidget);
      expect(find.text('Không có kết quả nào.'), findsNothing);
      await h.end();
    });
  }

  testWidgets('one account that is offline is one message', (tester) async {
    final h = await _pump(tester, {
      'd': (_) async => const Err(SourceError(SourceErrorKind.offline)),
    }, place: 'cloud:d');
    await _send(h);
    expect(find.text('Không có mạng.'), findsOneWidget);
    expect(find.text('Không trả lời'), findsNothing);
    expect(find.byType(KChip), findsNothing);
    await h.end();
  });

  testWidgets(
    'an album of an account that is not viewed opens there and plays',
    (tester) async {
      final h = await _pump(tester, {
        'c': (_) async => libraryAnswer('c', ['1']),
        'd': (_) async => libraryAnswer('d', ['1']),
      });
      final db = h.container.read(appDatabaseProvider);
      for (final uid in ['c', 'd']) {
        // An account is its source and its mount: without both nothing plays.
        await addMount(
          db,
          await addSource(db, kind: 'subsonic', uid: uid, name: uid),
          root: 'https://$uid.example.test',
        );
      }
      String? viewed() =>
          h.container.read(viewedCloudAccountUidProvider('subsonic'));
      h.container.listen(viewedCloudAccountUidProvider('subsonic'), (_, _) {});
      await _send(h);
      final other = viewed() == 'd' ? 'c' : 'd';

      await tester.tap(_tileOf(CloudAlbumTile, other));
      await tester.pumpAndSettle();
      expect(
        tester.widget<CloudAlbumPage>(find.byType(CloudAlbumPage)).accountUid,
        other,
      );
      expect(viewed(), other);
      final covers = tester.widgetList<CloudCover>(
        find.descendant(
          of: find.byType(CloudAlbumPage),
          matching: find.byType(CloudCover),
        ),
      );
      expect(covers, isNotEmpty);
      expect(covers.map((c) => c.accountUid).toSet(), {other});

      await tester.tap(find.text('$other-track'));
      await tester.pumpAndSettle();
      final played = await db
          .customSelect(
            'SELECT s.uid AS account, t.locator FROM tracks t '
            'JOIN sources s ON s.id = t.source_id WHERE t.id = '
            '${h.playback.calls.single.tracks.single.value}',
          )
          .getSingle();
      expect(played.data, {'account': other, 'locator': '$other-track'});
      await h.end();
    },
  );

  testWidgets('a page over the screen cancels the search, and going back asks '
      'once more', (tester) async {
    final hung = <CancelToken>[];
    final h = await _pump(tester, {
      'c': (_) async => libraryAnswer('c', ['1']),
      'd': (_) =>
          Completer<Result<CloudLibrarySearchResult, SourceError>>().future,
    }, onAsk: (uid, cancel) => uid == 'd' ? hung.add(cancel) : null);
    await h.type('song');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _frames(tester);
    expect(hung.single.isCancelled, isFalse);

    await tester.tap(find.byType(AlbumCard).hitTestable().first);
    await _frames(tester);
    expect(hung.single.isCancelled, isTrue);

    h.container.read(routerProvider).pop();
    await _frames(tester);
    expect(hung, hasLength(2));
    expect(hung.last.isCancelled, isFalse);
    await h.end();
  });

  testWidgets('an account signed in while the screen was away is asked again', (
    tester,
  ) async {
    final login = <String>{};
    var signedIn = false;
    var asks = 0;
    final h = await _pump(tester, {
      'd': (_) async {
        asks++;
        return signedIn
            ? libraryAnswer('d', ['1'])
            : const Err(SourceError(SourceErrorKind.authFailed));
      },
    }, needsLogin: login);
    await _send(h);
    expect(find.text('Cần đăng nhập lại'), findsOneWidget);

    await tester.tap(bottomBarButton('Trang chủ'));
    await tester.pumpAndSettle();
    signedIn = true;
    login.remove('d');
    await tester.tap(byIconButton('Tìm kiếm'));
    await tester.pumpAndSettle();
    expect(asks, 2);
    expect(find.byType(CloudSongRow), findsOneWidget);
    await h.end();
  });

  testWidgets('"Đã ghim" asks the library and the pinned places, and asks '
      'nothing again on the way back', (tester) async {
    final asked = <String>[];
    Future<Result<CloudLibrarySearchResult, SourceError>> answer(String uid) {
      asked.add(uid);
      return Future.value(libraryAnswer(uid, ['$uid song']));
    }

    final h = await _pump(
      tester,
      {'c': (_) => answer('c')},
      playing: {youtube, audius},
      stored: {
        'online.sources': {
          'used': <String, int>{},
          'pins': [audius],
        },
        'search.scope': 'pinned',
      },
    );
    await _send(h);
    expect(_runner.callsOf(audius, 'music.search'), 1);
    expect(_runner.callsOf(youtube, 'music.search'), 0);
    expect(asked, isEmpty);
    expect(find.byType(SongTile), findsWidgets);

    await tester.tap(find.text('Tất cả').last);
    await tester.pumpAndSettle();
    expect(_runner.callsOf(youtube, 'music.search'), 1);
    expect(asked, ['c']);
    expect(h.container.read(searchPinnedOnlyProvider), isFalse);

    await tester.tap(find.text('Đã ghim'));
    await tester.pumpAndSettle();
    expect(find.byType(CloudSongRow), findsNothing);
    expect(_runner.calls, hasLength(2));
    expect(asked, ['c']);
    await h.end();
  });

  testWidgets('with nothing pinned "Đã ghim" is dimmed and means every place', (
    tester,
  ) async {
    final h = await _pump(
      tester,
      {
        'c': (_) async => libraryAnswer('c', ['1']),
      },
      stored: {'search.scope': 'pinned'},
    );
    await _send(h);
    expect(find.byType(CloudSongRow), findsOneWidget);
    final scope = tester.widget<KSegmented<bool>>(
      find.byType(KSegmented<bool>),
    );
    expect(scope.value, isFalse);
    expect(scope.segments.first.enabled, isFalse);
    await h.end();
  });
}
