import 'package:flutter_test/flutter_test.dart';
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

import '../../support/cloud_account_search_support.dart';
import '../../support/icon_button_finders.dart';
import '../settings/ai/ai_skills_host.dart' show loadAppFont;
import 'search_source_support.dart';
import 'search_test_support.dart';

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
  void Function()? onRead,
}) async {
  final (h, _) = await pumpSourceSearch(
    tester,
    place: place,
    overrides: [
      cloudSearchUnlockedOverride(ValueNotifier(unlocked)),
      ...cloudSearchOverrides(
        withRegistry: false,
        accounts: () {
          onRead?.call();
          return Stream.value([
            for (final uid in answers.keys) cloudAccount(uid),
          ]);
        },
        adapter: (uid) => FakeCloudBrowse(
          onLibrarySearch: (_, token, _) => answers[uid]!(token),
        ),
      ),
    ],
  );
  h.container.read(testPlaying.notifier).set(const {});
  await tester.pumpAndSettle();
  return h;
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
    var reads = 0;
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
      onRead: () => reads++,
    );
    expect(find.byType(SearchPlaceButton), findsNothing);
    await _send(h);
    expect(find.byType(SongTile), findsWidgets);
    expect(find.byType(CloudSongRow), findsNothing);
    expect((reads, asks), (0, 0));
    await h.end();
  });

  testWidgets('cloud accounts alone give the button, rows, cards and failure '
      'lines', (tester) async {
    final h = await _pump(tester, {
      'c': (_) async => libraryAnswer('c', ['Cloud Song']),
      'd': (_) async => const Err(SourceError(SourceErrorKind.authFailed)),
      'e': (_) async => const Err(SourceError(SourceErrorKind.protocol)),
    });
    expect(byIconButton('Nơi tìm: Tất cả'), findsOneWidget);
    await _send(h);

    expect(
      tester.widget<CloudSongRow>(find.byType(CloudSongRow)).anyAccount,
      isTrue,
    );
    expect(find.text('Cần đăng nhập lại'), findsOneWidget);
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
    (SourceErrorKind.protocol, 'Không kết nối được c.', true),
    (SourceErrorKind.authFailed, 'c: Cần đăng nhập lại', false),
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
        await tester.scrollUntilVisible(
          find.text(line),
          200,
          scrollable: find.byType(Scrollable).last,
        );

        if (!retries) {
          expect(find.text('Thử lại'), findsNothing);
        } else {
          failing = false;
          await tester.ensureVisible(find.text('Thử lại'));
          await tester.tap(find.text('Thử lại'));
          await tester.pumpAndSettle();
          expect(find.text(line), findsNothing);
          expect(find.text('Second page'), findsOneWidget);
        }
        await h.end();
      },
    );
  }
}
