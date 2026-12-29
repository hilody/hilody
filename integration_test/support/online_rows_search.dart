import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/ui/rows/online_top_result_card.dart';
import 'package:hilody/src/online/ui/rows/online_top_result_text.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/online/ui/online_ui_support.dart';
import '../../test/online/ui/results_test_support.dart';
import 'online_rows_data.dart';
import 'online_rows_expect.dart';
import 'online_rows_finders.dart';
import 'online_rows_search_cards.dart';
import 'online_rows_shots.dart';

/// Opens the results page of the scripted search in [view] with [results]
/// shown as the answer; [filtered] is what any chip's filter answers.
Future<void> openSearchResults(
  WidgetTester tester,
  RowsView view,
  Brightness brightness,
  SearchResults results, {
  SearchResults? filtered,
}) async {
  await tester.pumpWidget(const SizedBox());
  final h = await pumpOnline(
    tester,
    location: resultsLocation,
    width: view.size?.width ?? 412,
    brightness: brightness,
    search: FakeSearch(results, searchKey),
    overrides: [
      ...resultsOverrides(FakePlay()),
      if (filtered != null)
        onlineFilteredSearchProvider.overrideWith2(
          (k) => FakeSearch(filtered, k.search, k.filter),
        ),
    ],
  );
  h.container
      .read(testCapabilities.notifier)
      .set(const OnlineCapabilities(album: true, artist: true, playlist: true));
  await applyRowsView(tester, view);
  await tester.pumpAndSettle();
}

SearchResults _oneKind({required bool grid}) => SearchResults(
  sections: const [PageSection(layout: SectionLayout.list, cards: searchCards)],
  pagingSection: 0,
  rowsLoaded: 0,
  oneKind: true,
  grid: grid,
);

const _ownFilter = 'Radio';

/// Opens the source's own filter, the one view that draws every kind of card
/// in one list or grid ("Tất cả" groups them by kind).
Future<void> _openOwnFilter(
  WidgetTester tester,
  RowsView view,
  Brightness brightness, {
  required bool grid,
}) async {
  await openSearchResults(
    tester,
    view,
    brightness,
    const SearchResults(
      sections: [],
      filters: [PageFilter(title: _ownFilter, input: 'radio')],
      rowsLoaded: 0,
    ),
    filtered: _oneKind(grid: grid),
  );
  await tester.tap(find.text(_ownFilter));
  await tester.pumpAndSettle();
}

/// The one-kind answer drawn as rows: line 2 and 3 of every kind of card.
Future<void> searchListStates(
  WidgetTester tester,
  RowsView view,
  Brightness brightness,
  RowsShots shot,
) async {
  await _openOwnFilter(tester, view, brightness, grid: false);
  final unknown = viL10n.libraryInfoUnknownArtist;
  await waitUntil(
    tester,
    () => mediaCard('Blinding Lights').evaluate().isNotEmpty,
    'the search rows',
  );
  expectRowLines(
    tester,
    'Blinding Lights',
    line2: 'The Weeknd',
    line3: 'After Hours',
  );
  expectRowLines(
    tester,
    'Perfect Duet',
    line2: 'Ed Sheeran, Beyoncé',
    line3: 'Divide',
  );
  expectRowLines(tester, 'Levitating', line2: unknown);
  expectRowLines(tester, 'Today’s Top Hits', line2: '50 bài');
  expectRowLines(tester, 'Chill Hits', line2: 'Playlist · $rowsSource');
  for (final title in ['Blinding Lights', 'Perfect Duet', 'Levitating']) {
    expectRowNumber(tester, title, position: null);
  }
  await shotOf(tester, shot, 'search-list', [mediaCard('Blinding Lights')]);
  await revealItem(tester, mediaCard('Dua Lipa'));
  expectRowLines(tester, 'RapCaviar', line2: 'Spotify', line3: '50 bài');
  expectRowLines(tester, 'Midnights', line2: 'Taylor Swift');
  expectRowLines(tester, 'Dua Lipa', line2: 'Nghệ sĩ · $rowsSource');
  for (final title in ['RapCaviar', 'Midnights', 'Dua Lipa']) {
    expectRowNumber(tester, title, position: null);
  }
  expect(rowOf(tester, 'Dua Lipa').circleLeading, isTrue);
  await shotOf(tester, shot, 'search-list-end', [
    mediaCard('RapCaviar'),
    mediaCard('Midnights'),
    mediaCard('Dua Lipa'),
  ]);
  expectNoErrors(tester, 'the search list');
}

/// The same answer as a grid of cards of their kind.
Future<void> searchGridStates(
  WidgetTester tester,
  RowsView view,
  Brightness brightness,
  RowsShots shot,
) async {
  await _openOwnFilter(tester, view, brightness, grid: true);
  final unknown = viL10n.libraryInfoUnknownArtist;
  await waitUntil(
    tester,
    () => gridCard('Blinding Lights').evaluate().isNotEmpty,
    'the search grid',
  );
  const track = OnlineCardKind.track;
  const playlist = OnlineCardKind.playlist;
  expectTile(
    tester,
    track,
    'Blinding Lights',
    subtitle: 'The Weeknd',
    detail: 'After Hours • 3:20',
  );
  expectTile(
    tester,
    track,
    'Perfect Duet',
    subtitle: 'Ed Sheeran, Beyoncé',
    detail: 'Divide • 4:19',
  );
  expectTile(tester, track, 'Levitating', subtitle: unknown, detail: '3:23');
  expectTile(tester, playlist, 'Today’s Top Hits', subtitle: '50 bài');
  await shotOf(tester, shot, 'search-grid', [
    gridCard('Blinding Lights'),
    gridCard('Perfect Duet'),
  ]);
  await revealItem(tester, gridCard('Dua Lipa'));
  expectTile(
    tester,
    playlist,
    'Chill Hits',
    subtitle: 'Playlist · $rowsSource',
  );
  expectTile(tester, playlist, 'RapCaviar', subtitle: 'Spotify');
  expectTile(
    tester,
    OnlineCardKind.album,
    'Midnights',
    subtitle: 'Taylor Swift',
  );
  expectTile(
    tester,
    OnlineCardKind.artist,
    'Dua Lipa',
    subtitle: 'Nghệ sĩ · $rowsSource',
  );
  await shotOf(
    tester,
    shot,
    'search-grid-end',
    [
      gridCard('Chill Hits'),
      gridCard('RapCaviar'),
      gridCard('Midnights'),
      gridCard('Dua Lipa'),
    ],
    whole: [gridCard('Midnights'), gridCard('Dua Lipa')],
  );
  expectNoErrors(tester, 'the search grid');
}

/// The lines of every top result card on screen, by title.
Map<String, List<String>> _topLines(WidgetTester tester) => {
  for (final t in tester.widgetList<OnlineTopResultText>(
    find.byType(OnlineTopResultText),
  ))
    t.title: t.lines,
};

/// The top result of a song, an album, a playlist and an artist.
Future<void> topResultStates(
  WidgetTester tester,
  RowsView view,
  Brightness brightness,
  RowsShots shot,
) async {
  final unknown = viL10n.libraryInfoUnknownArtist;
  for (final (name, cards) in [
    ('top-song-album', topSongAndAlbum),
    ('top-playlist-artist', topPlaylistAndArtist),
  ]) {
    await openSearchResults(
      tester,
      view,
      brightness,
      SearchResults(
        sections: [
          PageSection(
            title: 'Top result',
            layout: SectionLayout.top,
            cards: cards,
          ),
        ],
        pagingSection: 0,
        rowsLoaded: 0,
      ),
    );
    await waitUntil(
      tester,
      () => _topLines(tester).length == cards.length,
      'the ${cards.length} top result cards of $name',
    );
    final lines = _topLines(tester);
    if (name == 'top-song-album') {
      expect(lines['Perfect Duet'], ['Ed Sheeran, Beyoncé', 'Divide']);
      expect(lines['Levitating'], [unknown, '3:23']);
      expect(lines['Divide'], ['Ed Sheeran', 'Deluxe']);
    } else {
      expect(lines['Chill Hits'], ['Playlist · $rowsSource']);
      expect(lines['RapCaviar'], ['Spotify', '50 bài']);
      expect(lines['Harry Styles'], ['9 Tr nghe']);
    }
    await shotOf(tester, shot, name, [find.byType(OnlineTopResultCard)]);
    expectNoErrors(tester, name);
  }
}
