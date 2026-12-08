import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/state/browse/browse_key.dart';
import 'package:kanaru/src/online/state/detail/online_detail_controller.dart';
import 'package:kanaru/src/online/state/paged/more_route.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_detail.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/contract/script_call.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../online_ui_support.dart' show sourceId;
import '../../../../packages/kanaru_ui/test/support/finders.dart'
    show byIconButton;
import 'detail_support.dart';

final _l10n = lookupAppLocalizations(const Locale('vi'));

const _head = DetailHeader(
  title: 'The Weeknd',
  subtitle: 'Canadian singer',
  description: 'Abel Tesfaye, born in Toronto.',
);

OnlineCard _hit(int i) => albumSong(i + 10, plays: i == 0 ? 12000000 : null);

Future<DetailHarness> _open(
  WidgetTester tester, {
  List<OnlineCard> tracks = const [],
  List<PageSection>? sections,
  double width = 412,
  DetailHeader head = _head,
  KRowNumberStyle numberStyle = KRowNumberStyle.onCover,
}) async {
  final h = await pumpDetail(
    tester,
    kind: OnlineCardKind.artist,
    id: 'ar1',
    nameHint: 'The Weeknd',
    width: width,
    numberStyle: numberStyle,
  );
  await h.answer(
    tester,
    answerWith(
      head: head,
      tracks: tracks,
      sections:
          sections ??
          [
            PageSection(
              title: 'Bài nổi bật',
              layout: SectionLayout.list,
              cards: [for (var i = 0; i < 7; i++) _hit(i)],
            ),
            const PageSection(
              title: 'Album',
              layout: SectionLayout.shelf,
              cards: [
                OnlineCard(
                  kind: OnlineCardKind.album,
                  id: 'al1',
                  title: 'After Hours',
                ),
              ],
            ),
          ],
    ),
  );
  return h;
}

void main() {
  testWidgets('a track without plays or subtitle shows its album', (
    tester,
  ) async {
    await _open(
      tester,
      tracks: [albumSong(0, album: 'Dawn FM')],
      sections: const [],
    );
    expect(find.text('Alone Again'), findsOneWidget);
    expect(find.text('Dawn FM'), findsOneWidget);
  });

  testWidgets('a round hero, "Nghệ sĩ · Audius" and the subtitle', (
    tester,
  ) async {
    await _open(tester);
    expect(tester.widget<KDetailHero>(find.byType(KDetailHero)).circle, isTrue);
    expect(find.text('Nghệ sĩ · Audius'), findsOneWidget);
    expect(find.text('Canadian singer'), findsOneWidget);
    expect(find.text('Abel Tesfaye, born in Toronto.'), findsOneWidget);
    expect(find.text(_l10n.onlineSourceLine('Audius')), findsOneWidget);
  });

  testWidgets('the row has shuffle only; it plays tracks, then list tracks', (
    tester,
  ) async {
    final h = await _open(tester, tracks: [albumSong(0), albumSong(1)]);
    expect(find.byTooltip(_l10n.libraryPlay), findsNothing);
    await tester.tap(find.byTooltip(_l10n.libraryShuffle));
    await tester.pump();
    final call = h.play.calls.single;
    expect(call.shuffle, isTrue);
    expect(call.page, (kind: OnlineCardKind.artist, title: 'The Weeknd'));
    expect(call.cards.map((c) => c.id), [
      't0',
      't1',
      for (var i = 0; i < 7; i++) 't${i + 10}',
    ]);
  });

  testWidgets('a list section shows five rows with plays and `›`', (
    tester,
  ) async {
    final h = await _open(tester);
    expect(find.text('Bài nổi bật'), findsOneWidget);
    // The cut list and the Album shelf each have one.
    expect(byIconButton('Xem tất cả'), findsNWidgets(2));
    expect(find.byType(KMediaCard), findsNWidgets(5));
    // The compact number format puts its own kind of space in the text.
    expect(
      find.textContaining(_l10n.onlinePlaysCount(12000000)),
      findsOneWidget,
    );
    // A tap plays the section's shown rows.
    await tester.tap(find.text('Scared To Live 11'));
    await tester.pump();
    final call = h.play.calls.single;
    expect(call.cards, hasLength(5));
    expect(call.tapped, 1);
    // A list inside the artist page is the artist's.
    expect(call.page, (kind: OnlineCardKind.artist, title: 'The Weeknd'));
  });

  testWidgets('`›` and the title open Xem tất cả of that section', (
    tester,
  ) async {
    final h = await _open(tester);
    await tester.tap(byIconButton('Xem tất cả').first);
    await tester.pumpAndSettle();
    expect(h.location, '/online/source/$sourceId/more');
    // The page lists all seven rows.
    expect(find.byType(KMediaCard), findsNWidgets(7));
    expect(find.text('7 bài'), findsOneWidget);
  });

  testWidgets('a list with a more script opens the paged page with ar', (
    tester,
  ) async {
    final h = await _open(
      tester,
      sections: [
        PageSection(
          title: 'Bài nổi bật',
          layout: SectionLayout.list,
          cards: [for (var i = 0; i < 3; i++) _hit(i)],
          moreCall: const ScriptCall(
            installId: sourceId,
            script: 'more',
            input: 'tok',
          ),
        ),
      ],
    );
    await tester.tap(byIconButton('Xem tất cả'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final top = h.router.routerDelegate.currentConfiguration.last;
    expect(
      (top as ImperativeRouteMatch).matches.uri.toString(),
      '/online/source/$sourceId/paged?sc=more&in=tok&t=B%C3%A0i+n%E1%BB%95i+b%E1%BA%ADt&ar=ar1&ok=artist&on=The+Weeknd',
    );
  });

  testWidgets('a section of five rows has no `›`', (tester) async {
    await _open(
      tester,
      sections: [
        PageSection(
          title: 'Bài nổi bật',
          layout: SectionLayout.list,
          cards: [for (var i = 0; i < 5; i++) _hit(i)],
        ),
      ],
    );
    expect(byIconButton('Xem tất cả'), findsNothing);
  });

  for (final width in [412.0, 1400.0]) {
    testWidgets('a song in a shelf is named after the artist at $width', (
      tester,
    ) async {
      final h = await _open(
        tester,
        width: width,
        sections: [
          PageSection(
            title: 'Videos',
            layout: SectionLayout.shelf,
            cards: [albumSong(0), albumSong(1)],
          ),
        ],
      );
      await tester.tap(find.text('Too Late'));
      await tester.pump();
      final call = h.play.calls.single;
      expect(call.cards.map((c) => c.id), ['t0', 't1']);
      expect(call.page, (kind: OnlineCardKind.artist, title: 'The Weeknd'));
    });
  }

  testWidgets('a song in Xem tất cả of an artist page is the artist\'s', (
    tester,
  ) async {
    final h = await _open(tester);
    await tester.tap(byIconButton('Xem tất cả').first);
    await tester.pumpAndSettle();
    expect(h.location, '/online/source/$sourceId/more');
    // The seventh row is only on the Xem tất cả page.
    await tester.tap(find.text('Scared To Live 15'));
    await tester.pump();
    expect(h.play.calls.single.page, (
      kind: OnlineCardKind.artist,
      title: 'The Weeknd',
    ));
  });

  testWidgets('shuffle on Xem tất cả of an artist page is the artist\'s', (
    tester,
  ) async {
    final h = await _open(tester);
    await tester.tap(byIconButton('Xem tất cả').first);
    await tester.pumpAndSettle();
    await tester.tap(byIconButton('Phát ngẫu nhiên'));
    await tester.pump();
    expect(h.play.calls.single.shuffle, isTrue);
    expect(h.play.calls.single.page, (
      kind: OnlineCardKind.artist,
      title: 'The Weeknd',
    ));
  });

  testWidgets('the top song of an artist page is named after the artist', (
    tester,
  ) async {
    final h = await _open(
      tester,
      sections: [
        PageSection(layout: SectionLayout.top, cards: [albumSong(1)]),
      ],
    );
    await tester.tap(find.text('Too Late'));
    await tester.pump();
    expect(h.play.calls.single.page, (
      kind: OnlineCardKind.artist,
      title: 'The Weeknd',
    ));
  });

  testWidgets('a › page of an artist with no name has no owner, so its songs '
      'play under the plugin', (tester) async {
    final h = await _open(
      tester,
      head: const DetailHeader(title: '  '),
      sections: [
        PageSection(
          title: 'Bài nổi bật',
          layout: SectionLayout.list,
          cards: [for (var i = 0; i < 3; i++) _hit(i)],
          moreCall: const ScriptCall(
            installId: sourceId,
            script: 'more',
            input: 'tok',
          ),
        ),
      ],
    );
    await tester.tap(byIconButton('Xem tất cả'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final top =
        h.router.routerDelegate.currentConfiguration.last
            as ImperativeRouteMatch;
    final route = moreRouteOf(top.matches.uri.queryParameters);
    expect(route, isNotNull);
    expect(route!.ownArtist, 'ar1');
    expect(route.owner, isNull);
  });

  testWidgets('Xem tất cả of an artist with no name plays with a blank page '
      'title, which names no queue', (tester) async {
    final h = await _open(tester, head: const DetailHeader(title: '  '));
    await tester.tap(byIconButton('Xem tất cả').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scared To Live 15'));
    await tester.pump();
    final page = h.play.calls.single.page;
    expect(page?.kind, OnlineCardKind.artist);
    expect(page?.title.trim(), isEmpty);
  });

  testWidgets('when the owner is refreshed under Xem tất cả the page leaves '
      'without a play', (tester) async {
    final h = await _open(tester);
    await tester.tap(byIconButton('Xem tất cả').first);
    await tester.pumpAndSettle();
    expect(h.location, '/online/source/$sourceId/more');
    final row = h.container.read(installedPluginProvider(sourceId)).value!;
    final BrowseKey key = (
      installId: sourceId,
      installedAt: row.installedAt,
      packageSha256: row.packageSha256,
    );
    h.container.invalidate(
      onlineDetailProvider((
        browse: key,
        kind: OnlineCardKind.artist,
        id: 'ar1',
      )),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Scared To Live 15'), findsNothing);
    expect(h.play.calls, isEmpty);
  });

  testWidgets('a shelf `›` opens its cards as a grid', (tester) async {
    final h = await _open(tester);
    await tester.tap(byIconButton('Xem tất cả').last);
    await tester.pumpAndSettle();
    expect(h.location, '/online/source/$sourceId/more');
    expect(find.text('Album'), findsWidgets);
    expect(find.text('Hết danh sách'), findsOneWidget);
  });

  testWidgets('the artist\'s own tracks are plain rows with covers', (
    tester,
  ) async {
    final h = await _open(
      tester,
      tracks: [albumSong(0), albumSong(1)],
      sections: const [],
    );
    expect(find.byType(KMediaCard), findsNWidgets(2));
    expect(find.text(_l10n.onlineTopSongsTitle), findsOneWidget);
    await tester.tap(find.text('Too Late'));
    await tester.pump();
    expect(h.play.calls.single.cards.map((c) => c.id), ['t0', 't1']);
  });

  for (final style in KRowNumberStyle.values) {
    testWidgets('the top songs have no numbers in the ${style.name} style', (
      tester,
    ) async {
      await _open(
        tester,
        tracks: [albumSong(0), albumSong(1), albumSong(2)],
        sections: const [],
        numberStyle: style,
      );
      final cards = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
      expect(cards, hasLength(3));
      expect(cards.map((c) => c.position), everyElement(isNull));
      expect(cards.map((c) => c.ranked), everyElement(isFalse));
      expect(find.byKey(KMediaCard.numberBadgeKey), findsNothing);
      expect(find.byKey(KMediaCard.numberColumnKey), findsNothing);
      // Both styles keep the cover.
      expect(
        find.descendant(
          of: find.byType(KMediaCard),
          matching: find.byType(KCover),
        ),
        findsNWidgets(3),
      );
    });
  }

  testWidgets('an album card of the shelf opens its page', (tester) async {
    final h = await _open(
      tester,
      sections: const [
        PageSection(
          title: 'Album',
          layout: SectionLayout.shelf,
          cards: [
            OnlineCard(
              kind: OnlineCardKind.album,
              id: 'al1',
              title: 'After Hours',
            ),
          ],
        ),
      ],
    );
    await tester.tap(find.text('After Hours'));
    await tester.pump();
    await tester.pump();
    expect(h.location, '/online/source/$sourceId/album/al1');
  });
}
