import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/library/ui/playlists/list/playlist_card.dart';
import 'package:kanaru/src/library/ui/songs/song_tile.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:material_ui/material_ui.dart';

import '../browse/support/library_fixture.dart';
import 'playlists/support/playlists_page_support.dart';
import 'support/detail_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

/// Bottom media padding the mobile shell reports while the dock floats over
/// the page (system inset + selection, mini player and bar).
const double _dock = 144;

/// Reports [_dock] of bottom padding, scrolls the list under [row] to its end
/// and expects the last [row] to end above the dock.
Future<void> _expectEndsAboveDock(WidgetTester tester, Finder row) async {
  tester.view.padding = const FakeViewPadding(bottom: _dock);
  addTearDown(tester.view.resetPadding);
  await tester.pumpAndSettle();
  await tester.drag(row.first, const Offset(0, -30000));
  await tester.pumpAndSettle();
  final last = tester.getRect(row.last);
  expect(
    last.bottom,
    lessThanOrEqualTo(tester.view.physicalSize.height - _dock),
  );
}

Future<void> _addSongs(LibraryHarness h, int count) async {
  for (var i = 0; i < count; i++) {
    final n = i.toString().padLeft(2, '0');
    await addLibraryTrack(
      h.db,
      source: h.sourceId,
      locator: 'Song $n.flac',
      title: 'Song $n',
      artists: ['Artist'],
      album: 'Album $n',
      year: 2020,
      durationMs: 185000,
    );
  }
}

void main() {
  testWidgets('the last song ends above the dock', (tester) async {
    final h = await pumpLibrary(tester, initial: '/library/songs');
    await _addSongs(h, 30);
    await h.settle(tester);
    await _expectEndsAboveDock(tester, find.byType(SongTile));
    await unmountApp(tester);
  });

  testWidgets('the last song of an album ends above the dock', (tester) async {
    final h = await pumpLibrary(tester, initial: '/library/songs', height: 600);
    await addAlbum(h, 'Blue', 'Zed', tracks: 30);
    await h.settle(tester);
    h.router.push(
      LibraryLocations.album(AlbumKey.decode(albumId('Blue', 'Zed'))!),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await h.settle(tester);
    await _expectEndsAboveDock(tester, find.byType(SongTile));
    await unmountApp(tester);
  });

  pageTest('the last playlist ends above the dock', (t) async {
    final h = await pumpPlaylistsPage(t);
    await seedPlaylists(t, h, [for (var i = 0; i < 14; i++) 'List $i']);
    t.view.physicalSize = const Size(400, 600);
    await _expectEndsAboveDock(t, find.byType(PlaylistCard));
  });
}
