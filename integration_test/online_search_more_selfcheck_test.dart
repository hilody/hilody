import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/link/pasted_link.dart';
import 'package:hilody/src/online/state/actions/online_radio.dart';
import 'package:hilody/src/online/state/link/link_pattern_provider.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/state/search/page_merge.dart';
import 'package:hilody/src/online/ui/results/results_chips.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/rows/online_top_result_card.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../test/online/ui/online_ui_support.dart';
import '../test/online/ui/results_test_support.dart';
import 'support/online_search_shots.dart';

/// Self-check of the search chips, pasting a link and radio from the top result
/// (plan U3b, 2026-12-06): a YouTube-shaped scripted answer (filters, a top
/// result, songs cut to 5 rows with `›`), the chips (rows, card grid), `›`
/// picking the Songs chip, a pasted link that opens a song or a playlist card, a
/// link no source can open, and a catastrophic link pattern that must end as
/// "no match" within 6 s. Mobile 412 x 915 and desktop 1280 x 800,
/// light and dark, as `<shell>/<step>-<light|dark>.png`.
///
/// Radio is under the card's ⋮ › Nâng cao.
///
/// Searches are scripted (`FakeSearch`, one per chip); the link pipeline is
/// the real one (real isolate matcher), only `resolve` is faked. Assertions
/// are about state (semantics, row counts, the radio seed); screenshots are
/// for comparing with `mockups/screens/10-online.md` and never fail a check.
///
/// Environment: `SHOT_DIR` as in `online_search_selfcheck_test.dart`.
/// Run: `it-prepare.sh <ref> linux online_search_more_selfcheck_test.dart`
/// then `it-run.sh <dir>` (see `parallel-worktrees.md`).
const _filters = [
  PageFilter(title: 'Songs & Videos', input: 'videos'),
  PageFilter(title: 'Playlists', input: 'playlists'),
  PageFilter(title: 'Channels', input: 'channels'),
];

const _scripts = {'search': 'search.js', 'resolve': 'resolve.js'};
const _linkPattern = r'^https://music\.example\.com/';
const _songLink = 'https://music.example.com/watch?v=JGwWNGJdvx8';
const _playlistLink = 'https://music.example.com/playlist?list=PL123';
const _otherLink = 'https://example.com/x';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final shell in const [mobileShell, desktopShell]) {
    for (final b in const [Brightness.light, Brightness.dark]) {
      final tag = '${shell.name} ${modeName(b)}';
      testWidgets('chips, › and radio, $tag', (tester) async {
        await _chipsAndRadio(tester, shell, b);
      });
      testWidgets('pasted links, $tag', (tester) async {
        await _pastedLinks(tester, shell, b);
      });
    }
  }
}

// ---------------------------------------------------------------------------
// Chips and Radio

SearchResults _defaultView() => firstResults(
  OnlinePage(
    filters: _filters,
    sections: [
      PageSection(
        title: 'Top result',
        layout: SectionLayout.top,
        cards: [topSong],
      ),
      PageSection(
        title: 'Songs',
        layout: SectionLayout.list,
        cards: songs(8),
        moreFilter: 'videos',
      ),
    ],
    next: 'n1',
  ),
);

SearchResults _songsView() => firstResults(
  OnlinePage(
    sections: [PageSection(layout: SectionLayout.list, cards: songs(12))],
    next: 'n2',
  ),
  oneKind: true,
);

SearchResults _gridView(String kind, OnlineCardKind cardKind) => firstResults(
  OnlinePage(
    sections: [
      PageSection(
        layout: SectionLayout.shelf,
        cards: [
          for (var i = 0; i < 6; i++)
            OnlineCard(kind: cardKind, id: '$kind$i', title: '$kind $i'),
        ],
      ),
    ],
  ),
  oneKind: true,
);

class _Radio implements OnlineRadio {
  final seeds = <String>[];

  @override
  Future<OnlinePlayResult> start(
    String installId,
    DeclaredScripts scripts,
    OnlineCard seed,
    String sourceName, {
    required RunCancel cancel,
  }) async {
    seeds.add(seed.id);
    return OnlinePlayResult.played;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The chip [label]; the part under it on "Tất cả" may hold the same words.
Finder _chip(String label) =>
    find.descendant(of: find.byType(ResultsChips), matching: find.text(label));

void _expectChip(WidgetTester tester, String label, {required bool on}) {
  final node = tester.getSemantics(_chip(label));
  final selected = isSemantics(isSelected: true);
  expect(node, on ? selected : isNot(selected), reason: label);
}

Future<void> _tapChip(WidgetTester tester, String label) async {
  await tester.ensureVisible(_chip(label));
  await tester.pumpAndSettle();
  await tester.tap(_chip(label));
  await tester.pumpAndSettle();
}

Future<void> _chipsAndRadio(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  Future<void> snap(String name) => saveShot(tester, shell, b, name);
  final semantics = tester.ensureSemantics();
  final radio = _Radio();
  final fakes = <String, FakeSearch>{};
  final views = <String, OnlineSearchView>{
    'videos': _songsView(),
    'playlists': _gridView('Playlist', OnlineCardKind.playlist),
    'channels': _gridView('Channel', OnlineCardKind.artist),
  };
  final h = await pumpOnline(
    tester,
    location: resultsLocation,
    width: shell.size.width,
    brightness: b,
    search: FakeSearch(_defaultView(), searchKey),
    overrides: [
      ...resultsOverrides(FakePlay()),
      onlineRadioProvider.overrideWithValue(radio),
      onlineSourceScriptsProvider(sourceId)
          .overrideWithValue(SourceReady(DeclaredScripts(sourceId, _scripts))),
      onlineFilteredSearchProvider.overrideWith2(
        (k) => fakes.putIfAbsent(
          k.filter,
          () => FakeSearch(
            views[k.filter] ?? const SearchLoading(),
            k.search,
            k.filter,
          ),
        ),
      ),
    ],
  );
  h.container
      .read(testCapabilities.notifier)
      .set(const OnlineCapabilities(related: true));
  await fitWindow(tester, shell);

  // Default answer: chips, top result with its ⋮, the list cut to 5 + ›.
  // The songs filter is the songs chip; the two others stay the source's own.
  for (final chip in ['Tất cả', 'Bài hát', 'Playlists', 'Channels']) {
    expect(_chip(chip), findsOneWidget, reason: chip);
  }
  expect(find.text('Songs & Videos'), findsNothing);
  _expectChip(tester, 'Tất cả', on: true);
  _expectChip(tester, 'Playlists', on: false);
  final more = find.descendant(
    of: find.byType(OnlineTopResultCard),
    matching: find.bySemanticsLabel('Tùy chọn khác'),
  );
  expect(more, findsOneWidget);
  expect(find.byType(OnlineCardRow), findsNWidgets(5));
  expect(iconButton(KIcons.chevronRight), findsOneWidget);
  await snap('chips-all-top-radio');

  await tester.tap(more);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Nâng cao'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Phát radio từ bài này'));
  await tester.pumpAndSettle();
  expect(radio.seeds, ['top']);

  // › picks the songs chip; its rows are all there.
  await tester.tap(iconButton(KIcons.chevronRight));
  await tester.pumpAndSettle();
  _expectChip(tester, 'Bài hát', on: true);
  _expectChip(tester, 'Tất cả', on: false);
  expect(find.byType(OnlineCardRow), findsWidgets);
  await snap('chips-songs-rows');

  // One-kind chips with cards of other kinds are a grid.
  await _tapChip(tester, 'Playlists');
  _expectChip(tester, 'Playlists', on: true);
  expect(find.byType(OnlineCardTile), findsWidgets);
  expect(find.byType(OnlineCardRow), findsNothing);
  await snap('chips-playlists-grid');

  await _tapChip(tester, 'Channels');
  _expectChip(tester, 'Channels', on: true);
  expect(find.byType(OnlineCardTile), findsWidgets);
  await snap('chips-channels-grid');

  // Back to Tất cả: the default answer is still there.
  await _tapChip(tester, 'Tất cả');
  _expectChip(tester, 'Tất cả', on: true);
  expect(find.byType(OnlineCardRow), findsNWidgets(5));
  await snap('chips-back-to-all');
  semantics.dispose();
}

// ---------------------------------------------------------------------------
// Pasted links

/// `resolve` that answers a playlist for a playlist link, else a song.
class _Browse implements OnlineBrowseClient {
  @override
  Future<OnlineResult<OnlineCard>> resolve(
    DeclaredScripts scripts,
    CheckedLink link, {
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) async => OnlineOk(
    link.normalized.contains('playlist')
        ? const OnlineCard(
            kind: OnlineCardKind.playlist,
            id: 'PL123',
            title: "Today's Top Hits",
          )
        : song('JGwWNGJdvx8', 'Shape of You', artist: 'Ed Sheeran'),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Pumps in real time until [ok] holds (the link matcher runs in an isolate,
/// so `pumpAndSettle` alone can return before it answers).
Future<void> _until(
  WidgetTester tester,
  bool Function() ok, {
  Duration max = const Duration(seconds: 8),
}) async {
  final end = DateTime.now().add(max);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('not shown in $max');
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

Future<OnlineHarness> _paste(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
  String link, {
  required String pattern,
}) async {
  final overrides = <Override>[
    ...resultsOverrides(FakePlay()),
    onlineBrowseClientProvider.overrideWithValue(_Browse()),
    linkPatternProvider(sourceId).overrideWith((ref) => pattern),
    onlineSourceScriptsProvider(sourceId)
        .overrideWithValue(SourceReady(DeclaredScripts(sourceId, _scripts))),
  ];
  final h = await pumpOnline(
    tester,
    width: shell.size.width,
    brightness: b,
    overrides: overrides,
  );
  h.container
      .read(testCapabilities.notifier)
      .set(const OnlineCapabilities(resolve: true, playlist: true));
  await fitWindow(tester, shell);
  await tester.enterText(find.byType(EditableText), link);
  await tester.pumpAndSettle();
  return h;
}

Future<void> _pastedLinks(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  Future<void> snap(String name) => saveShot(tester, shell, b, name);

  // A song link: "Mở link" row, then Từ link with one song.
  var h = await _paste(tester, shell, b, _songLink, pattern: _linkPattern);
  expect(find.text('Mở link'), findsOneWidget);
  await snap('link-input-row');
  await tester.tap(find.text('Mở link'));
  await _until(tester, () => find.byType(OnlineCardRow).evaluate().isNotEmpty);
  expect(find.text('Shape of You'), findsOneWidget);
  expect(find.byType(OnlineCardRow), findsOneWidget);
  expect(h.history, isEmpty, reason: 'a link is never a recent search');
  await snap('link-song');

  // A playlist link: one card.
  h = await _paste(tester, shell, b, _playlistLink, pattern: _linkPattern);
  await tester.tap(find.text('Mở link'));
  await _until(tester, () => find.byType(OnlineCardTile).evaluate().isNotEmpty);
  expect(find.text("Today's Top Hits"), findsOneWidget);
  expect(h.history, isEmpty);
  await snap('link-playlist-card');

  // A link the pattern does not match: message and the store button.
  h = await _paste(tester, shell, b, _otherLink, pattern: _linkPattern);
  await tester.tap(find.text('Mở link'));
  await _until(
    tester,
    () => find.text('Không nguồn nào mở được link này.').evaluate().isNotEmpty,
  );
  expect(find.text('Tìm trong kho plugin'), findsOneWidget);
  expect(find.byType(OnlineCardRow), findsNothing);
  await snap('link-no-match');
  await tester.tap(find.text('Tìm trong kho plugin'));
  await tester.pumpAndSettle();
  expect(h.locationWithQuery, '/settings/plugins?kind=streaming');

  // A catastrophic pattern: the matcher is killed, the page says no match
  // within seconds instead of freezing.
  final redos = 'https://music.example.com/${'a' * 40}!';
  h = await _paste(
    tester,
    shell,
    b,
    redos,
    pattern: r'^https://music\.example\.com/(a+)+$',
  );
  await tester.tap(find.text('Mở link'));
  await _until(
    tester,
    () => find.text('Không nguồn nào mở được link này.').evaluate().isNotEmpty,
    max: const Duration(seconds: 6),
  );
  await snap('link-redos-no-match');
}
