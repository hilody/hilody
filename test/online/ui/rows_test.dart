import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_song_row.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/state/play_failure_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/media/domain/remote_covers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/state/remote_covers_provider.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/library/ui/menus/more_button.dart';
import 'package:hilody/src/online/ui/rows/online_favorite_button.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_cloud_source.dart';
import '../../support/fake_remote_covers.dart';
import 'online_ui_support.dart' show sourceId;
import 'results_test_support.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget row, {
  bool playing = false,
  FakeRemoteCovers? covers,
  List<Override> extra = const [],
}) async {
  final container = ProviderContainer(
    overrides: [
      if (covers != null) remoteCoversProvider.overrideWithValue(covers),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      // No favourites, and no database to read them from.
      onlineFavoriteLocatorsProvider.overrideWith(
        (ref, installId) => Stream.value(const <String>{}),
      ),
      if (playing)
        isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
      ...extra,
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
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

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold)));

void main() {
  testWidgets('a track row shows title, artist, length and plays on tap', (
    tester,
  ) async {
    var plays = 0;
    await _pump(
      tester,
      OnlineCardRow(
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

  OnlineCard withExtras({
    String? artist = 'The Weeknd',
    String? subtitle,
    int? plays,
    String? album,
  }) => OnlineCard(
    kind: OnlineCardKind.track,
    id: 'x',
    title: 'Blinding Lights',
    artist: artist,
    subtitle: subtitle,
    album: album == null ? null : CardRef(name: album),
    plays: plays,
  );

  Future<void> pumpRow(
    WidgetTester tester,
    OnlineCard card, {
    bool showPlays = false,
    bool showAlbum = true,
  }) => _pump(
    tester,
    OnlineCardRow(
      card: card,
      listKey: const SearchListKey(searchKey),
      showPlays: showPlays,
      showAlbum: showAlbum,
      onPlay: () {},
    ),
  );

  testWidgets('a track: artist on line 2, subtitle on line 3', (tester) async {
    await pumpRow(
      tester,
      withExtras(subtitle: '1,2 Tr lượt xem', album: 'After Hours'),
    );
    expect(find.text('The Weeknd'), findsOneWidget);
    expect(find.text('1,2 Tr lượt xem'), findsOneWidget);
    expect(find.text('After Hours'), findsNothing);
  });

  testWidgets('a track without subtitle shows its album on line 3', (
    tester,
  ) async {
    await pumpRow(tester, withExtras(album: 'After Hours'));
    expect(find.text('After Hours'), findsOneWidget);
  });

  testWidgets('an album page shows no third line', (tester) async {
    await pumpRow(tester, withExtras(album: 'After Hours'), showAlbum: false);
    expect(find.text('After Hours'), findsNothing);
  });

  testWidgets('a track without artist says so; the subtitle stays on line 3', (
    tester,
  ) async {
    await pumpRow(tester, withExtras(artist: null, subtitle: 'Hybrid Factory'));
    expect(find.text(_l10n(tester).libraryInfoUnknownArtist), findsOneWidget);
    expect(find.text('Hybrid Factory'), findsOneWidget);
  });

  for (final kind in [
    OnlineCardKind.album,
    OnlineCardKind.playlist,
    OnlineCardKind.artist,
  ]) {
    testWidgets(
      'a ${kind.name} row: artist line 2, subtitle line 3, no album',
      (tester) async {
        await _pump(
          tester,
          OnlineCardRow(
            card: OnlineCard(
              kind: kind,
              id: 'k',
              title: 'Dawn FM',
              artist: 'The Weeknd',
              subtitle: '2022',
              album: const CardRef(name: 'After Hours'),
            ),
            listKey: const SearchListKey(searchKey),
            onPlay: () {},
          ),
        );
        expect(find.text('Dawn FM'), findsOneWidget);
        final card = tester.widget<KMediaCard>(find.byType(KMediaCard));
        expect(card.line2, 'The Weeknd');
        expect(card.line3, '2022');
        expect(find.text('After Hours'), findsNothing);
      },
    );
  }

  testWidgets('a non-track row without artist has its subtitle on line 2', (
    tester,
  ) async {
    await _pump(
      tester,
      OnlineCardRow(
        card: const OnlineCard(
          kind: OnlineCardKind.album,
          id: 'k',
          title: 'Dawn FM',
          subtitle: '2022',
        ),
        listKey: const SearchListKey(searchKey),
        onPlay: () {},
      ),
    );
    final card = tester.widget<KMediaCard>(find.byType(KMediaCard));
    expect(card.line2, '2022');
    expect(card.line3, isNull);
    expect(find.text(_l10n(tester).libraryInfoUnknownArtist), findsNothing);
  });

  testWidgets('plays are on line 3 when there is no subtitle', (tester) async {
    await pumpRow(
      tester,
      withExtras(plays: 12000000, album: 'After Hours'),
      showPlays: true,
    );
    final text = find.textContaining(_l10n(tester).onlinePlaysCount(12000000));
    expect(text, findsOneWidget);
    expect(find.text('The Weeknd'), findsOneWidget);
    expect(find.text('After Hours'), findsNothing);
  });

  testWidgets('the subtitle wins over plays', (tester) async {
    await pumpRow(
      tester,
      withExtras(subtitle: '2020', plays: 12000000),
      showPlays: true,
    );
    expect(find.text('2020'), findsOneWidget);
    expect(
      find.textContaining(_l10n(tester).onlinePlaysCount(12000000)),
      findsNothing,
    );
  });

  testWidgets('a ranked row shows its position on the cover', (tester) async {
    await _pump(
      tester,
      OnlineCardRow(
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
      OnlineCardRow(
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
      const OnlineCardRow(card: artistCard, listKey: SearchListKey(searchKey)),
    );
    expect(
      tester.getSemantics(find.text('Dua Lipa')),
      isNot(isSemantics(hasTapAction: true)),
    );
    semantics.dispose();
  });

  testWidgets('a track row has a heart and a more button', (tester) async {
    await _pump(
      tester,
      OnlineCardRow(
        card: song('a', 'Shape of You'),
        listKey: const SearchListKey(searchKey),
        onPlay: () {},
      ),
    );
    expect(find.byType(OnlineFavoriteButton), findsOneWidget);
    expect(find.byType(LibraryMoreButton), findsOneWidget);
  });

  testWidgets('an artist row has neither a heart nor a more button', (
    tester,
  ) async {
    await _pump(
      tester,
      const OnlineCardRow(card: artistCard, listKey: SearchListKey(searchKey)),
    );
    expect(find.byType(OnlineFavoriteButton), findsNothing);
    expect(find.byType(LibraryMoreButton), findsNothing);
  });

  testWidgets('the row played from this page is marked while it plays', (
    tester,
  ) async {
    final row = OnlineCardRow(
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

  for (final cloud in [false, true]) {
    testWidgets('a current row that stopped says why (cloud: $cloud)', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        cloud
            ? CloudSongRow(
                kind: CloudKind(fakeCloudEntry(FakeCloudServer())),
                accountUid: 'u',
                accountName: 'Navi',
                listKey: 'k',
                song: const CloudSongItem(
                  accountUid: 'u',
                  locator: 'a',
                  relPath: 'Starboy.flac',
                ),
                onPlay: () {},
              )
            : const OnlineCardRow(
                card: OnlineCard(
                  kind: OnlineCardKind.track,
                  id: 'a',
                  title: 'Starboy',
                ),
                listKey: SearchListKey(searchKey),
              ),
        playing: true,
        extra: [
          currentFailureProvider.overrideWithValue(
            const PlayFailure(PlayFailureKind.busy, sourceName: 'Audius'),
          ),
          cloudFavoriteLocatorsProvider.overrideWith(
            (ref, uid) => Stream.value(const <String>{}),
          ),
        ],
      );
      if (cloud) {
        container.listen(cloudPlayedIdsProvider('k'), (_, _) {});
        container.read(cloudPlayedIdsProvider('k').notifier).record({
          'a': const TrackId(7),
        });
      } else {
        container
            .read(playedIdsProvider(const SearchListKey(searchKey)).notifier)
            .record({'a': const TrackId(7)});
      }
      await tester.pumpAndSettle();
      final card = tester.widget<KMediaCard>(find.byType(KMediaCard));
      expect(card.line3, _l10n(tester).playbackRowSourceNoAnswer('Audius'));
      expect((card.line3Strong, card.dimmed), (true, false));
    });
  }

  const files = RemoteCoverFiles(
    thumbPath: '/cache/online-covers/g/c.thumb.jpg',
    fullPath: '/cache/online-covers/g/c.full.jpg',
  );

  testWidgets('a ranked track row shows the plugin cover and keeps its badge', (
    tester,
  ) async {
    final covers = FakeRemoteCovers(answer: files);
    addTearDown(covers.close);
    await _pump(
      tester,
      covers: covers,
      const OnlineCardRow(
        card: OnlineCard(
          kind: OnlineCardKind.track,
          id: 'a',
          title: 'Blinding Lights',
          artworkUrl: 'https://cdn.example/a.jpg',
        ),
        listKey: SearchListKey(searchKey),
        rank: 1,
      ),
    );
    await tester.pump();
    final cover = tester.widget<KCover>(find.byType(KCover));
    expect((cover.image! as FileImage).file.path, files.thumbPath);
    expect(find.byType(KCoverNumberBadge), findsOneWidget);
    expect(covers.loads.single.ref.installId, sourceId);
    expect(covers.loads.single.ref.itemId, 'a');
  });

  testWidgets('a numbered row shows a plain badge on its cover', (
    tester,
  ) async {
    await _pump(
      tester,
      OnlineCardRow(
        card: song('a', 'Starboy'),
        listKey: const SearchListKey(searchKey),
        number: 3,
      ),
    );
    final badge = tester.widget<KCoverNumberBadge>(
      find.byType(KCoverNumberBadge),
    );
    expect(badge.number, 3);
    expect(badge.top, isFalse);
    // The row hands the number to the card, which draws it by the style.
    final card = tester.widget<KMediaCard>(find.byType(KMediaCard));
    expect(card.position, 3);
    expect(card.ranked, isFalse);
    expect(find.byType(KEqualizerIcon), findsNothing);
  });

  testWidgets('the playing row shows the equalizer over its cover', (
    tester,
  ) async {
    final row = OnlineCardRow(
      card: song('a', 'Starboy'),
      listKey: const SearchListKey(searchKey),
      rank: 1,
    );
    final container = await _pump(tester, row, playing: true);
    expect(find.byType(KEqualizerIcon), findsNothing);
    container
        .read(playedIdsProvider(const SearchListKey(searchKey)).notifier)
        .record({'a': const TrackId(7)});
    await tester.pump();
    expect(find.byType(KEqualizerIcon), findsOneWidget);
    expect(find.byType(KCoverNumberBadge), findsOneWidget);
  });

  testWidgets('a shelf card shows the plugin cover', (tester) async {
    final covers = FakeRemoteCovers(answer: files);
    addTearDown(covers.close);
    await _pump(
      tester,
      covers: covers,
      const SizedBox(
        width: 160,
        child: OnlineCardTile(
          listKey: SearchListKey(searchKey),
          card: OnlineCard(
            kind: OnlineCardKind.album,
            id: 'al',
            title: 'After Hours',
            artworkUrl: 'https://cdn.example/al.jpg',
          ),
        ),
      ),
    );
    await tester.pump();
    final cover = tester.widget<KCover>(find.byType(KCover));
    expect((cover.image! as FileImage).file.path, files.thumbPath);
    expect(covers.loads.single.ref.kind, RemoteCoverKind.album);
  });

  for (final artist in [null, 'The Weeknd']) {
    testWidgets('a grid album card with artist $artist: line 2 only', (
      tester,
    ) async {
      await _pump(
        tester,
        SizedBox(
          width: 160,
          child: OnlineCardTile(
            listKey: const SearchListKey(searchKey),
            card: OnlineCard(
              kind: OnlineCardKind.album,
              id: 'al',
              title: 'After Hours',
              artist: artist,
              subtitle: '2020',
            ),
          ),
        ),
      );
      // The artist, else the subtitle goes up; a grid card has no line 3.
      expect(find.text('2020'), findsNWidgets(artist == null ? 1 : 0));
      expect(find.text('The Weeknd'), findsNWidgets(artist == null ? 0 : 1));
    });
  }

  testWidgets('removing a row releases its load; a rebuild does not reload', (
    tester,
  ) async {
    final covers = FakeRemoteCovers();
    addTearDown(covers.close);
    Widget app({required bool show}) => ProviderScope(
      overrides: [
        remoteCoversProvider.overrideWithValue(covers),
        nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
        onlineFavoriteLocatorsProvider.overrideWith(
          (ref, installId) => Stream.value(const <String>{}),
        ),
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Material(
            child: show
                ? OnlineCardRow(
                    card: const OnlineCard(
                      kind: OnlineCardKind.track,
                      id: 'a',
                      title: 'Blinding Lights',
                      artworkUrl: 'https://cdn.example/a.jpg',
                    ),
                    listKey: const SearchListKey(searchKey),
                    onPlay: () {},
                  )
                : const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(show: true));
    await tester.pump();
    expect(covers.held, 1);
    // A new row instance with an equal card asks for nothing more.
    await tester.pumpWidget(app(show: true));
    await tester.pump();
    expect(covers.loads, hasLength(1));
    await tester.pumpWidget(app(show: false));
    await tester.pump();
    await tester.pump();
    expect(covers.held, 0);
    expect(covers.released, 1);
  });
}
