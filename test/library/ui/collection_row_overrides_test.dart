import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/ui/collections/album_tile.dart';
import 'package:hilody/src/library/ui/menus/more_button.dart';
import 'package:hilody/src/library/ui/playlists/list/playlist_tile.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'menus/menu_fixtures.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

const _album = AlbumSummary(
  key: 'not a key',
  title: 'Divide',
  artist: 'Ed Sheeran',
  year: 2017,
  trackCount: 12,
  durationMs: 2760000,
  coverKey: null,
  addedAt: 0,
);

PlaylistSummary _playlist() => PlaylistSummary(
  id: 1,
  uid: 'u1',
  name: 'Road Trip',
  description: 'For the car',
  isFavorites: false,
  trackCount: 3,
  durationMs: 600000,
  createdAt: 0,
  updatedAt: 0,
  autoCovers: const [],
);

Future<void> _pump(
  WidgetTester tester,
  List<Widget> rows, {
  double width = 400,
  double textScale = 1,
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/songs',
    width: width,
    overrides: [
      localCopiesUiProvider.overrideWithValue(
        LocalCopiesUi(rowMark: (context, id) => const Text('mark')),
      ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: ListView(children: rows)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('detailLine replaces the third line, else it stays', (
    tester,
  ) async {
    await _pump(tester, const [AlbumTile(album: _album)]);
    expect(find.textContaining('12 songs'), findsOneWidget);
    await _pump(tester, [
      const AlbumTile(album: _album, detailLine: 'album size'),
      PlaylistTile(playlist: _playlist(), detailLine: 'list size'),
    ]);
    expect(find.text('album size'), findsOneWidget);
    expect(find.text('list size'), findsOneWidget);
    expect(find.textContaining('12 songs'), findsNothing);
    expect(find.text('For the car'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('a subtitle replaces the second line and ▶ can be left out', (
    tester,
  ) async {
    await _pump(tester, [
      const AlbumTile(album: _album),
      PlaylistTile(playlist: _playlist()),
    ]);
    expect(find.byIcon(KIcons.play), findsNWidgets(2));
    await _pump(tester, [
      const AlbumTile(album: _album, subtitle: 'Album', showPlay: false),
      PlaylistTile(
        playlist: _playlist(),
        subtitle: 'Playlist',
        showPlay: false,
      ),
    ]);
    expect(find.text('Album'), findsOneWidget);
    expect(find.text('Playlist'), findsOneWidget);
    expect(find.textContaining('Ed Sheeran'), findsNothing);
    expect(find.textContaining('3 songs'), findsNothing);
    expect(find.byIcon(KIcons.play), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('detailAction only runs itself', (tester) async {
    var taps = 0;
    await _pump(tester, [
      AlbumTile(
        album: _album,
        detailAction: IconButton(
          key: const Key('album action'),
          onPressed: () => taps++,
          icon: const Icon(KIcons.close),
        ),
      ),
      PlaylistTile(
        playlist: _playlist(),
        detailAction: IconButton(
          key: const Key('list action'),
          onPressed: () => taps++,
          icon: const Icon(KIcons.close),
        ),
      ),
    ]);
    await tester.tap(find.byKey(const Key('album action')));
    await tester.tap(find.byKey(const Key('list action')));
    await tester.pumpAndSettle();
    expect(taps, 2);
    // No menu opened, and no page: the album key would only log, the
    // playlist page is not a route of this host and would throw.
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('two end buttons leave room for the name at 360 px, 200 %', (
    tester,
  ) async {
    const action = IconButton(onPressed: null, icon: Icon(KIcons.close));
    await _pump(
      tester,
      [
        const AlbumTile(album: _album, detailAction: action),
        PlaylistTile(playlist: _playlist(), detailAction: action),
      ],
      width: 360,
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(LibraryMoreButton), findsNWidgets(2));
    for (final name in ['Divide', 'Road Trip']) {
      expect(tester.getSize(find.text(name)).width, greaterThan(60));
    }
    await unmountApp(tester);
  });

  testWidgets('showRowMark false leaves the mark out', (tester) async {
    final track = trackInfo();
    SongTile tile({required bool mark}) => SongTile(
      info: track,
      index: 0,
      ids: [track.id],
      playContext: const PlayContext(PlayContextKind.songs),
      showRowMark: mark,
    );
    await _pump(tester, [tile(mark: true)]);
    expect(find.text('mark'), findsOneWidget);
    await _pump(tester, [tile(mark: false)]);
    expect(find.text('mark'), findsNothing);
    await unmountApp(tester);
  });
}
