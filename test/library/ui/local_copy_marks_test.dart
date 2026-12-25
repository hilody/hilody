import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/playlists/playlist_page.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/playback/state/cloud_account_resolver.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_playback_commands.dart';
import '../browse/support/library_fixture.dart';
import 'menus/menu_fixtures.dart';
import 'support/library_harness.dart';

/// Where the app draws what an extension says about local copies: the mark on
/// song rows and the line of a playlist or album page.
final _targets = <KeepTarget>[];

LocalCopiesUi _ui({required int? Function() marked}) => LocalCopiesUi(
  headerLine: (context, target) {
    _targets.add(target);
    return Text('line of ${target.kind}');
  },
  rowMark: (context, id) =>
      id == marked() ? const Text('Offline') : const SizedBox.shrink(),
);

void main() {
  setUp(_targets.clear);

  for (final (kind, width) in [('album', 390.0), ('playlist', 1200.0)]) {
    testWidgets('the $kind page has the line under Play', (tester) async {
      final key = albumKeyFor(
        album: 'Divide',
        albumArtist: null,
        artists: const ['Ed Sheeran'],
      )!;
      final h = await pumpLibrary(
        tester,
        width: width,
        overrides: [
          localCopiesUiProvider.overrideWithValue(_ui(marked: () => null)),
        ],
        extraRoutes: [
          GoRoute(
            path: '/playlist/:uid',
            builder: (context, state) =>
                PlaylistPage(uid: state.pathParameters['uid']!),
          ),
        ],
      );
      late int id;
      late String uid;
      await tester.runAsync(() async {
        id = await addLibraryTrack(
          h.db,
          source: h.sourceId,
          locator: 'perfect',
          album: 'Divide',
          artists: const ['Ed Sheeran'],
        );
        uid = await PlaylistRepository(h.db)
            .createPlaylist(name: 'Road Trip', tracks: [TrackId(id)]);
      });
      h.router.go(
        kind == 'album' ? LibraryLocations.album(key) : '/playlist/$uid',
      );
      await h.settle(tester);
      expect(find.text('line of $kind'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('line of $kind')).dy,
        greaterThan(tester.getBottomLeft(find.text('Play')).dy),
      );
      expect(_targets.last.trackIds, [id]);
      expect(_targets.last.key, kind == 'album' ? key.encode() : uid);
      expect(_targets.last.title, kind == 'album' ? 'Divide' : 'Road Trip');
    });
  }

  testWidgets('the mark leads the third line of its own song only', (
    tester,
  ) async {
    int? kept;
    final h = await pumpLibrary(
      tester,
      overrides: [
        localCopiesUiProvider.overrideWithValue(_ui(marked: () => kept)),
      ],
    );
    await tester.runAsync(() async {
      kept = await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'perfect',
        album: 'Divide',
      );
      await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'dive',
        album: 'Multiply',
      );
    });
    await h.settle(tester);
    expect(find.byType(SongTile), findsNWidgets(2));
    expect(find.text('Offline'), findsOneWidget);
    double left(String text) => tester.getTopLeft(find.text(text)).dx;
    expect(left('Offline'), left('perfect'));
    expect(left('Divide'), greaterThan(left('Offline')));
    // The other row looks as it does without an extension.
    expect(left('Multiply'), left('dive'));
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.text('perfect')).label,
      contains('Offline'),
    );
    semantics.dispose();
  });

  for (final (name, unavailable, cloud) in [
    ('a song that cannot play', false, CloudAvailability.needsLogin),
    ('a missing song', true, CloudAvailability.available),
  ]) {
    testWidgets('$name says why and shows no mark', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackCommandsProvider.overrideWithValue(FakePlaybackCommands()),
            favoriteTrackIdsProvider.overrideWith(
              (ref) => Stream.value(const {}),
            ),
            isCurrentTrackProvider.overrideWith((ref, id) => false),
            cloudAccountResolverProvider.overrideWithValue(
              (ref, info) => (
                uid: 'uid',
                kind: SourceKind.subsonic,
                name: 'NAS',
                availability: cloud,
                block: null,
                refreshesSongs: false,
              ),
            ),
            localCopiesUiProvider.overrideWithValue(
              _ui(marked: () => trackInfo().id.value),
            ),
          ],
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SongTile(
                info: trackInfo(),
                index: 0,
                ids: [trackInfo().id],
                playContext: const PlayContext(PlayContextKind.songs),
                unavailable: unavailable,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(SongTile), findsOneWidget);
      expect(find.text('Offline'), findsNothing);
    });
  }

  testWidgets('on an album page the mark stands alone', (tester) async {
    int? kept;
    final key = albumKeyFor(
      album: 'Divide',
      albumArtist: null,
      artists: const ['Ed Sheeran'],
    )!;
    final h = await pumpLibrary(
      tester,
      overrides: [
        localCopiesUiProvider.overrideWithValue(_ui(marked: () => kept)),
      ],
    );
    await tester.runAsync(() async {
      kept = await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'perfect',
        album: 'Divide',
        artists: const ['Ed Sheeran'],
      );
    });
    h.router.go(LibraryLocations.album(key));
    await h.settle(tester);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text(' · '), findsNothing);
  });

  for (final (page, width) in [
    ('songs', 390.0),
    ('album', 390.0),
    ('playlist', 1200.0),
  ]) {
    testWidgets('an extension that throws leaves the $page page whole', (
      tester,
    ) async {
      final key = albumKeyFor(
        album: 'Divide',
        albumArtist: null,
        artists: const ['Ed Sheeran'],
      )!;
      final h = await pumpLibrary(
        tester,
        width: width,
        overrides: [
          localCopiesUiProvider.overrideWithValue(
            LocalCopiesUi(
              rowMark: (context, id) => throw StateError('mark'),
              headerLine: (context, target) => throw StateError('line'),
            ),
          ),
        ],
        extraRoutes: [
          GoRoute(
            path: '/playlist/:uid',
            builder: (context, state) =>
                PlaylistPage(uid: state.pathParameters['uid']!),
          ),
        ],
      );
      late String uid;
      await tester.runAsync(() async {
        final id = await addLibraryTrack(
          h.db,
          source: h.sourceId,
          locator: 'perfect',
          album: 'Divide',
          artists: const ['Ed Sheeran'],
        );
        uid = await PlaylistRepository(h.db)
            .createPlaylist(name: 'Road Trip', tracks: [TrackId(id)]);
      });
      if (page != 'songs') {
        h.router.go(
          page == 'album' ? LibraryLocations.album(key) : '/playlist/$uid',
        );
      }
      await h.settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('perfect'), findsOneWidget);
      if (page != 'songs') expect(find.text('Play'), findsOneWidget);
    });
  }
}
