import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart' show SourceKind, TrackStatus;
import 'package:kanaru/src/library/state/browse/selection_providers.dart'
    show selectionDurationReaderProvider;
import 'package:kanaru/src/library/ui/selection/selection_bar.dart';
import 'package:kanaru/src/library/ui/selection/selection_row.dart';
import 'package:kanaru/src/library/ui/songs/song_row_placeholder.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../browse/support/library_fixture.dart';
import '../../../database/support/test_db.dart';
import '../../../support/blocked_source_support.dart';
import '../../../support/icon_button_finders.dart';
import '../add_to_playlist/support/picker_host.dart' show l10nOf;
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'selection_support.dart';

/// Songs of three kinds in the database: an online song of plugin install
/// `inst-1` (Audius), a missing local file and a present local song.
class _Songs {
  _Songs(this.online, this.missing, this.local);
  final TrackId online;
  final TrackId missing;
  final TrackId local;
}

/// Opens the panel on the songs; [withOnline] false leaves the online one out.
Future<(LibraryHarness, _Songs)> _openPanel(
  WidgetTester tester, {
  bool withOnline = true,
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/songs',
    selectionBar: const LibrarySelectionBar(),
    overrides: [
      ...blockedSourceOverrides(),
      // The summary drops songs that left the library from the selection;
      // here the panel's own rows are under test, so it drops nothing.
      selectionDurationReaderProvider.overrideWithValue(
        (db, ids) async => (durationMs: 0, absent: <TrackId>[]),
      ),
    ],
  );
  final plugin = await addSource(
    h.db,
    kind: SourceKind.plugin,
    name: 'Audius',
    root: 'inst-1',
  );
  final online = await addLibraryTrack(
    h.db,
    source: plugin,
    locator: 'r1',
    title: 'Shape of You',
    artists: ['Ed Sheeran'],
    album: 'Divide',
    status: TrackStatus.remote,
  );
  final missing = await addLibraryTrack(
    h.db,
    source: h.sourceId,
    locator: 'gone.flac',
    title: 'Levitating',
    status: TrackStatus.missing,
  );
  final local = await addLibraryTrack(
    h.db,
    source: h.sourceId,
    locator: 'here.flac',
    title: 'Blinding Lights',
    artists: ['The Weeknd'],
  );
  final songs = _Songs(TrackId(online), TrackId(missing), TrackId(local));
  h.selection.addRange([
    if (withOnline) songs.online,
    songs.missing,
    songs.local,
  ]);
  await tester.pump();
  await tester.tap(byIconButton('Show the selected songs'));
  await h.settle(tester, rounds: 3);
  return (h, songs);
}

/// The card of the panel row titled [title] (the songs page under the panel
/// has cards of its own).
KMediaCard? _card(WidgetTester tester, String title) => tester
    .widgetList<KMediaCard>(
      find.descendant(
        of: find.byType(SelectedSongRow),
        matching: find.byType(KMediaCard),
      ),
    )
    .where((c) => c.title == title)
    .firstOrNull;

void main() {
  final en = l10nOf('en');

  testWidgets('an online song of an installed plugin shows its row', (
    tester,
  ) async {
    await _openPanel(tester);
    final card = _card(tester, 'Shape of You')!;
    expect(card.line2, 'Ed Sheeran');
    expect(card.line3, 'Divide');
    expect(card.dimmed, isFalse);
    expect(card.broken, isFalse);
    await unmountApp(tester);
  });

  testWidgets('an online song of a removed plugin is dimmed and says why', (
    tester,
  ) async {
    final (h, _) = await _openPanel(tester);
    h.container.read(testSourcesProvider.notifier).set(removedSources());
    await tester.pump();
    final card = _card(tester, 'Shape of You')!;
    expect(card.line3, en.libraryMenuPluginGone('Audius'));
    expect(card.dimmed, isTrue);
    expect(card.broken, isTrue);
    await unmountApp(tester);
  });

  testWidgets('a missing local file stays a placeholder', (tester) async {
    await _openPanel(tester, withOnline: false);
    expect(find.byType(SelectedSongRow), findsOneWidget);
    expect(find.byType(SongRowPlaceholder), findsOneWidget);
    expect(_card(tester, 'Levitating'), isNull);
    expect(_card(tester, 'Blinding Lights'), isNotNull);
    await unmountApp(tester);
  });
}
