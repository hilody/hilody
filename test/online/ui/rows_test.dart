import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/rows/online_song_row.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'results_test_support.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget row, {
  bool playing = false,
}) async {
  final container = ProviderContainer(
    overrides: [
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      if (playing)
        isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Material(child: row)),
      ),
    ),
  );
  return container;
}

void main() {
  testWidgets('a track row shows title, artist, length and plays on tap', (
    tester,
  ) async {
    var plays = 0;
    await _pump(
      tester,
      OnlineSongRow(
        card: song('a', 'Shape of You', artist: 'Ed Sheeran'),
        listKey: const SearchListKey(searchKey),
        onPlay: () => plays++,
      ),
    );
    expect(find.text('Shape of You'), findsOneWidget);
    expect(find.text('Ed Sheeran'), findsOneWidget);
    expect(find.text('3:20'), findsOneWidget);
    await tester.tap(find.text('Shape of You'));
    expect(plays, 1);
  });

  testWidgets('a ranked row shows its position on the cover', (tester) async {
    await _pump(
      tester,
      OnlineSongRow(
        card: song('a', 'Blinding Lights'),
        listKey: const SearchListKey(searchKey),
        rank: 2,
        onPlay: () {},
      ),
    );
    expect(find.text('2'), findsOneWidget);
    final cover = tester.getRect(find.byType(KCover));
    final badge = tester.getRect(find.byType(KCoverNumberBadge));
    expect(cover.bottomRight.dx - badge.right, lessThan(KSpace.x2));
    expect(cover.bottomRight.dy - badge.bottom, lessThan(KSpace.x2));
    expect(badge.top, greaterThan(cover.center.dy));
  });

  testWidgets('a row without a rank has no badge', (tester) async {
    await _pump(
      tester,
      OnlineSongRow(
        card: song('a', 'Blinding Lights'),
        listKey: const SearchListKey(searchKey),
        onPlay: () {},
      ),
    );
    for (final n in ['1', '2', '3']) {
      expect(find.text(n), findsNothing);
    }
  });

  testWidgets('an artist row does nothing on tap', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      const OnlineSongRow(card: artistCard, listKey: SearchListKey(searchKey)),
    );
    expect(
      tester.getSemantics(find.text('Dua Lipa')),
      isNot(isSemantics(hasTapAction: true)),
    );
    semantics.dispose();
  });

  testWidgets('the row played from this page is marked while it plays', (
    tester,
  ) async {
    final row = OnlineSongRow(
      card: song('a', 'Starboy'),
      listKey: const SearchListKey(searchKey),
      onPlay: () {},
    );
    final container = await _pump(tester, row, playing: true);
    expect(tester.widget<KMediaCard>(find.byType(KMediaCard)).current, isFalse);
    container
        .read(playedIdsProvider(const SearchListKey(searchKey)).notifier)
        .record({'a': const TrackId(7)});
    await tester.pumpAndSettle();
    final card = tester.widget<KMediaCard>(find.byType(KMediaCard));
    expect(card.current, isTrue);
    expect(card.currentLabel, 'Đang phát');
  });
}
