import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/fake_remote_playback.dart';
import '../../../shell/support/desktop_now_playing_host.dart';
import '../../../support/async_settle.dart';

/// Answers the facts of the port by song title, so each song has its own.
class _Entry implements OnlineSongEntry {
  _Entry(this.provider);

  final Provider<OnlineSongLinks> Function(OnlineSongKey) provider;

  @override
  ProviderListenable<OnlineSongLinks> linksOf(OnlineSongKey song) =>
      provider(song);

  @override
  Future<OnlineSongLinks> readLinks(
    ProviderContainer container,
    OnlineSongKey song,
  ) async => container.read(provider(song));
}

const _a1 = OnlinePlace(location: '/online/artists/a1', name: 'The Weeknd');
const _a2 = OnlinePlace(location: '/online/artists/a2', name: 'Daft Punk');
const _al = OnlinePlace(location: '/online/albums/al1', name: 'Starboy');

/// Both artists and the album have pages.
const _full = OnlineSongLinks(
  artists: [
    OnlineTextPiece('The Weeknd', place: _a1),
    OnlineTextPiece(' & '),
    OnlineTextPiece('Daft Punk', place: _a2),
  ],
  album: OnlineAlbum('Starboy', place: _al),
);

/// Only the first artist has a page, no album page.
const _one = OnlineSongLinks(
  artists: [
    OnlineTextPiece('The Weeknd', place: _a1),
    OnlineTextPiece(' & Daft Punk'),
  ],
  album: OnlineAlbum('Starboy'),
);

/// A removed plugin: the texts are plain.
const _gone = OnlineSongLinks(
  artists: [OnlineTextPiece('The Weeknd & Daft Punk')],
  album: OnlineAlbum('Starboy'),
);

final _routes = <RouteBase>[
  GoRoute(
    path: '/online/artists/:id',
    builder: (_, s) =>
        Text('online artist ${s.pathParameters['id']} ${s.extra}'),
  ),
  GoRoute(
    path: '/online/albums/:id',
    builder: (_, s) =>
        Text('online album ${s.pathParameters['id']} ${s.extra}'),
  ),
  GoRoute(
    path: '/library/artists/:id',
    builder: (_, _) => const Text('library artist'),
  ),
  GoRoute(
    path: '/library/albums/:id',
    builder: (_, _) => const Text('library album'),
  ),
];

/// Now Playing over two online songs ("Shape of You" playing, "Blinding
/// Lights" next); [facts] gives the port's answer for each by title.
Future<DesktopHost> _open(
  WidgetTester tester,
  OnlineSongLinks Function(String artistText) facts,
) async {
  final host = await pumpDesktopShell(
    tester,
    routes: _routes,
    play: false,
    remoteTracks: 2,
    remote: FakeRemotePlayback(),
    overrides: [
      onlineSongEntryProvider.overrideWithValue(
        _Entry((song) => Provider((ref) => facts(song.artistText ?? ''))),
      ),
    ],
  );
  await host.run(tester, () async {
    await host.h.db.customStatement(
      "UPDATE tracks SET artist = 'The Weeknd & Daft Punk', "
      "album = 'Starboy' WHERE title = 'Shape of You'",
    );
    await host.h.db.customStatement(
      "UPDATE tracks SET artist = 'Bruno Mars', album = 'Doo-Wops' "
      "WHERE title = 'Blinding Lights'",
    );
    await host.h.play();
    await host.h.c.pause();
  });
  host.container.read(nowPlayingPanelProvider.notifier).open();
  await tester.pump();
  await settleSlide(tester);
  await settleIo(tester);
  return host;
}

String _location(DesktopHost host) =>
    host.router!.routerDelegate.currentConfiguration.last.matchedLocation;

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pump();
  await tester.pump();
}

void main() {
  const artists = 'The Weeknd, Daft Punk';

  testWidgets('one artist page: the line opens it with the name', (
    tester,
  ) async {
    final host = await _open(tester, (_) => _one);
    expect(find.text('The Weeknd & Daft Punk'), findsOneWidget);
    await _tap(tester, 'The Weeknd & Daft Punk');
    expect(_location(host), '/online/artists/a1');
    expect(find.text('online artist a1 The Weeknd'), findsOneWidget);
    await tester.pump();
    expect(host.container.read(nowPlayingPanelProvider).open, isFalse);
  });

  testWidgets('several artist pages: the picker offers each name', (
    tester,
  ) async {
    final host = await _open(tester, (_) => _full);
    await _tap(tester, 'The Weeknd & Daft Punk');
    // The picker lists the names; the line itself shows both in one text.
    expect(find.text('Daft Punk'), findsOneWidget);
    await tester.tap(find.text('Daft Punk'));
    await tester.pumpAndSettle();
    expect(_location(host), '/online/artists/a2');
    await settleIo(tester);
  });

  testWidgets('a name without a page is not offered, never a library page', (
    tester,
  ) async {
    final host = await _open(
      tester,
      (_) => const OnlineSongLinks(
        artists: [
          OnlineTextPiece('The Weeknd', place: _a1),
          OnlineTextPiece(' & Daft Punk'),
        ],
        album: OnlineAlbum('Starboy'),
      ),
    );
    await _tap(tester, 'The Weeknd & Daft Punk');
    // One page only: no picker, straight to it.
    expect(find.text('Daft Punk'), findsNothing);
    expect(_location(host), '/online/artists/a1');
    expect(find.text('library artist'), findsNothing);
  });

  testWidgets('the album line opens the plugin album page', (tester) async {
    final host = await _open(tester, (_) => _full);
    await _tap(tester, 'Starboy');
    expect(_location(host), '/online/albums/al1');
    expect(find.text('online album al1 Starboy'), findsOneWidget);
  });

  testWidgets('no page, removed or locked: plain text that goes nowhere', (
    tester,
  ) async {
    final host = await _open(tester, (_) => _gone);
    final start = _location(host);
    await _tap(tester, 'The Weeknd & Daft Punk');
    await _tap(tester, 'Starboy');
    expect(_location(host), start);
    expect(find.text('library artist'), findsNothing);
    expect(find.text('library album'), findsNothing);
    // The line still shows every name.
    expect(find.text('The Weeknd & Daft Punk'), findsOneWidget);
    expect(find.text(artists), findsNothing);
  });

  testWidgets('the next song does not keep the previous song links', (
    tester,
  ) async {
    final host = await _open(
      tester,
      (artistText) => artistText.contains('Bruno') ? _gone : _full,
    );
    await host.run(tester, host.h.c.next);
    await settleIo(tester);
    final start = _location(host);
    await _tap(tester, 'Bruno Mars');
    expect(_location(host), start);
  });
}
