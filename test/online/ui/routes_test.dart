import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/state/browse/source_page_controller.dart';
import 'package:hilody/src/online/state/see_all/see_all_ref.dart';
import 'package:hilody/src/online/ui/genre/online_genre_list_page.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/see_all/online_more_page.dart';

import 'genre/genre_support.dart';
import 'online_ui_support.dart';
import 'source/source_page_fakes.dart' show FakePage;
import 'source/source_page_support.dart'
    show listSection, loadedSections, readyPage;

void main() {
  testWidgets('/online still builds its own page', (tester) async {
    await pumpOnline(tester, location: '/online');
    expect(find.text(stubText), findsOneWidget);
  });

  testWidgets('input route resolves without ?q=', (tester) async {
    await pumpOnline(tester);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '',
    );
  });

  testWidgets('input route resolves with ?q=', (tester) async {
    await pumpOnline(
      tester,
      location: OnlineLocations.input(sourceId, q: 'Shape of You'),
    );
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'Shape of You',
    );
  });

  testWidgets('results route resolves and shows the query', (tester) async {
    await pumpOnline(
      tester,
      location: OnlineLocations.results(sourceId, 'Blinding Lights'),
    );
    expect(find.text('Kết quả cho “Blinding Lights”'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  });

  for (final (name, q) in [('blank', ' '), ('2001 characters', 'a' * 2001)]) {
    testWidgets('results with a $name query leave after the frame', (
      tester,
    ) async {
      final h = await pumpOnline(tester);
      h.router.push(OnlineLocations.results(sourceId, q));
      await tester.pumpAndSettle();
      expect(h.location, '/online/search/$sourceId');
      expect(find.byType(EditableText), findsOneWidget);
    });
  }

  testWidgets('a plugin list still loading does not redirect', (tester) async {
    final h = await pumpOnline(tester, plugin: const AsyncLoading());
    expect(h.location, '/online/search/$sourceId');
    expect(find.text(stubText), findsNothing);
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('an install that is gone goes to the root, once', (tester) async {
    final h = await pumpOnline(tester, plugin: const AsyncData(null));
    expect(h.location, '/online');
    expect(find.text(stubText), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  });

  group('Thể loại route', () {
    testWidgets('resolves to the genre list page and runs genre.js', (
      tester,
    ) async {
      final env = await pumpGenre(tester, location: genresLocation);
      expect(find.byType(OnlineGenreListPage), findsOneWidget);
      expect(env.client.genreLists, hasLength(1));
    });

    testWidgets('an install that is gone goes to the root, once', (
      tester,
    ) async {
      final env = await pumpGenre(
        tester,
        location: genresLocation,
        plugin: const AsyncData(null),
      );
      await tester.pumpAndSettle();
      expect(env.h.location, '/online');
      expect(find.byType(OnlineGenreListPage), findsNothing);
    });
  });

  group('Xem tất cả route', () {
    testWidgets('opens the section a tab link names', (tester) async {
      final key = (
        installId: sourceId,
        installedAt: audius().installedAt,
        packageSha256: audius().packageSha256,
      );
      final h = await pumpOnline(
        tester,
        location: '/online',
        overrides: [
          sourcePageProvider(key).overrideWith(
            () => FakePage(readyPage(loadedSections([listSection('Hot', 7)]))),
          ),
        ],
      );
      unawaited(
        h.router.push(OnlineLocations.seeAll(sourceId, const TabSeeAll(0, 0))),
      );
      await tester.pumpAndSettle();
      expect(h.location, '/online/source/$sourceId/more');
      expect(find.text('Hot'), findsOneWidget);
      expect(find.byType(OnlineCardRow), findsNWidgets(7));
    });

    for (final query in [
      '',
      '?from=tab',
      '?from=tab&tab=20&s=0',
      '?from=album&tab=0&s=0',
    ]) {
      testWidgets('a link with "$query" leaves after the frame', (
        tester,
      ) async {
        final h = await pumpOnline(tester);
        unawaited(h.router.push('/online/source/$sourceId/more$query'));
        await tester.pumpAndSettle();
        expect(h.location, '/online/search/$sourceId');
      });
    }
  });

  group('paged route', () {
    testWidgets('a valid query opens the more page and runs its script', (
      tester,
    ) async {
      final env = await pumpGenre(
        tester,
        location: '/online/source/$sourceId/paged?sc=more&in=tok&t=Hot',
      );
      expect(find.byType(OnlineMorePage), findsOneWidget);
      expect(env.client.pages.single.script?.script, 'more');
    });

    for (final query in [
      '',
      '?sc=more',
      '?sc=music.genre&t=Hot',
      '?sc=more&t=Hot&g=2',
      '?sc=more&t=Hot&ar=',
    ]) {
      testWidgets('a link with "$query" leaves after the frame', (
        tester,
      ) async {
        final env = await pumpGenre(
          tester,
          location: '/online/source/$sourceId/paged$query',
        );
        await tester.pumpAndSettle();
        expect(env.h.location, '/online');
        expect(find.byType(OnlineMorePage), findsNothing);
        expect(env.client.calls, isEmpty);
      });
    }
  });
}
