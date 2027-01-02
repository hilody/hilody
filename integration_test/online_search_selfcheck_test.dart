import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/queue_store.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/ui/browse/play_actions.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/actions/online_copy_link.dart';
import 'package:hilody/src/online/ui/rows/online_top_result_card.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/tracks/play_window.dart';
import 'package:hilody/src/online/domain/results/chip_cards.dart';
import 'package:hilody/src/online/domain/results/result_kind.dart';
import 'package:hilody/src/online/ui/results/results_chips.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/state/search/play_queue_cards.dart';
import 'package:hilody/src/online/ui/online_root/online_search_root.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/search/online_results_page.dart';
import 'package:hilody/src/playback/domain/playback_commands.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/catalog/repo_url.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../test/lyrics/support/fake_plugin_runner.dart';
import '../test/online/tracks/tracks_test_support.dart';
import '../test/online/ui/failure_test_support.dart';
import '../test/online/ui/online_ui_support.dart';
import '../test/online/ui/results_test_support.dart';
import '../test/plugins/data/store_test_support.dart';
import '../test/support/app_harness.dart';
import '../test/support/memory_settings_store.dart';
import 'support/harness.dart';
import 'support/online_search_shots.dart';

/// Self-check of online search (U0a): every state of the input page, the
/// results page and the search root as screenshots (mobile 412 x 915 and
/// desktop 1280 x 800, light and dark), the F3 hand-off to the plugin
/// settings, the tap-to-play cost, and (with `LIVE=1`) the real Audius search
/// on the real app.
///
/// Pages are reached through the router: no screen links to them yet. The
/// states come from a scripted search controller (`FakeSearch`), so they do
/// not depend on a network or a plugin. Screenshots are for comparing with
/// `mockups/screens/10-online.md` and `00-online-parts.md` by eye and never
/// fail a check.
///
/// Environment (or `--dart-define=NAME=value`):
/// - `SHOT_DIR`: folder that gets `{mobile,desktop}/<name>-<light|dark>.png`.
///   Without it Linux has no folder and every PNG is printed as `KSHOT` lines.
/// - `LIVE=1`: also run the live path. Needs the plugins clone served at
///   `http://localhost:8765/plugins.json` (`python3 -m http.server 8765` in
///   `hilody-plugins/`) and network. Without it that check is skipped.
///
/// The cost check prints lines that start with `MEASURE`.
///
/// Run through the main checkout's `main-build.sh`:
/// `tool/integration_test.sh linux online_search_selfcheck_test.dart`
/// (that script isolates XDG dirs and copies the fixture library the live
/// check needs).
const _servedRepository = 'http://localhost:8765/plugins.json';

const _recent = [
  'Blinding Lights',
  'Shape of You',
  'Levitating',
  'Save Your Tears',
  'Starboy',
];

const _suggestions = [
  'Blinding Lights',
  'Blinding Lights (Remix)',
  'Blinding Lights - Acoustic',
  'Blinding Lights Live',
  'Blinding Lights Slowed',
  'Blinding Lights The Weeknd',
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final shell in const [mobileShell, desktopShell]) {
    for (final b in const [Brightness.light, Brightness.dark]) {
      final tag = '${shell.name} ${modeName(b)}';
      testWidgets('input page states, $tag', (tester) async {
        await _inputStates(tester, shell, b);
      });
      testWidgets('results page states, $tag', (tester) async {
        await _resultsStates(tester, shell, b);
      });
      testWidgets('200 % text, $tag', (tester) async {
        await _largeTextStates(tester, shell, b);
      });
      testWidgets('search root, $tag', (tester) async {
        await _rootStates(tester, shell, b);
      });
    }
  }

  testWidgets(
    'F3: the needs-config icon opens the plugin settings and Back returns',
    (tester) async {
      await _openPluginSettingsAndBack(tester);
    },
    // The real app needs the in-memory test database of the harness.
    skip: !Platform.isLinux,
  );

  test('MEASURE tap to playTracks for a 20-row and a 200-row window', () async {
    for (final rows in const [20, 200]) {
      await _measure(rows);
    }
  });

  testWidgets(
    'live: Audius search, tap row 2, the queue and the tracks are written',
    (tester) async {
      await _livePath(tester);
    },
    skip: !liveEnabled,
  );
}

// ---------------------------------------------------------------------------
// Input page

Future<OnlineHarness> _openInput(
  WidgetTester tester,
  ShotShell shell,
  Brightness b, {
  List<String> history = const [],
  List<String> suggestions = const [],
}) async {
  final h = await pumpOnline(
    tester,
    width: shell.size.width,
    brightness: b,
    history: history,
    suggestions: suggestions,
  );
  await fitWindow(tester, shell);
  return h;
}

Future<void> _inputStates(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  Future<void> snap(String name) => saveShot(tester, shell, b, name);
  final field = find.byType(EditableText);

  await _openInput(tester, shell, b);
  expect(find.byType(KEmpty), findsOneWidget);
  await snap('input-empty-history');

  await _openInput(tester, shell, b, history: _recent);
  expect(find.text('Tìm gần đây'), findsOneWidget);
  await snap('input-history');

  await _openInput(
    tester,
    shell,
    b,
    history: _recent,
    suggestions: _suggestions,
  );
  await tester.enterText(field, 'blinding');
  await tester.pumpAndSettle();
  expect(find.text('Blinding Lights (Remix)'), findsOneWidget);
  await snap('input-suggestions');

  await _openInput(tester, shell, b);
  await tester.enterText(field, 'Levitating');
  await tester.pumpAndSettle();
  await snap('input-typed-only');

  final h = await _openInput(tester, shell, b, history: _recent);
  await tester.tap(iconButton(KIcons.close).at(1));
  await tester.pumpAndSettle();
  expect(h.history, [
    'Blinding Lights',
    'Levitating',
    'Save Your Tears',
    'Starboy',
  ]);
  await snap('input-undo-snackbar');

  await _openInput(tester, shell, b, history: _recent);
  await tester.tap(find.text('Xoá tất cả'));
  await tester.pumpAndSettle();
  expect(find.text('Xoá mọi tìm kiếm gần đây?'), findsOneWidget);
  await snap('input-clear-all-dialog');
}

// ---------------------------------------------------------------------------
// Results page

Future<FakeSearch> _openResultsPage(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
  OnlineSearchView view, {
  TestClock? clock,
  double textScale = 1,
  List<String> missing = const [],
}) async {
  final (_, search) = await openResults(
    tester,
    view,
    width: shell.size.width,
    brightness: b,
    clock: clock,
    textScale: textScale,
    missing: missing,
  );
  await fitWindow(tester, shell);
  return search;
}

Future<void> _scroll(WidgetTester tester, double dy) async {
  await tester.drag(find.byType(CustomScrollView), Offset(0, dy));
  await tester.pumpAndSettle();
}

/// The songs chip: the one that pages; "Tất cả" never does.
Future<void> _songsChip(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(ResultsChips),
      matching: find.text('Bài hát'),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _resultsStates(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  Future<void> snap(String name) => saveShot(tester, shell, b, name);
  Future<void> open(OnlineSearchView v, {TestClock? clock}) =>
      _openResultsPage(tester, shell, b, v, clock: clock);

  await open(const SearchLoading());
  await snap('results-loading');

  await open(resultsOf(rows: 12));
  expect(find.byType(OnlineCardRow), findsWidgets);
  await snap('results-top-list-shelf');

  // The top result card of every kind (mockup 00-top-result-bg).
  await _openTopKinds(tester, shell, b, _topKindsFirst);
  expect(find.byType(OnlineTopResultCard), findsNWidgets(3));
  expect(find.text('Không rõ nghệ sĩ'), findsOneWidget);
  expect(find.bySemanticsLabel(RegExp('^Blinding Lights, ')), findsWidgets);
  await snap('results-top-kinds');
  await _openTopKinds(tester, shell, b, _topKindsSecond);
  expect(find.byType(OnlineTopResultCard), findsNWidgets(3));
  await snap('results-top-kinds-2');
  await _scroll(tester, -400);
  await snap('results-scrolled-title-in-header');

  await open(resultsOf(rows: 12, next: 'p2', paging: const PagingLoading()));
  await _songsChip(tester);
  await _scroll(tester, -3000);
  expect(find.text('Đang tải thêm…'), findsOneWidget);
  await snap('results-loading-more');

  await open(resultsOf(rows: 12, next: 'p2', paging: _pagingFailed()));
  await _songsChip(tester);
  await _scroll(tester, -3000);
  await snap('results-paging-footer-failure');

  await open(const SearchEmpty());
  await snap('results-no-results');

  await open(failed(OnlineFailureKind.network));
  await snap('results-offline');

  await open(failed(OnlineFailureKind.server));
  await snap('results-server-down');

  await open(failed(OnlineFailureKind.needsConfig, fields: ['API key']));
  await snap('results-needs-config');

  final clock = TestClock();
  final search = await _openResultsPageWithClock(tester, shell, b, clock);
  await snap('results-429-counting');
  await clock.advance(tester, const Duration(seconds: 61));
  await tester.pump(const Duration(milliseconds: 300));
  await snap('results-429-ready');
  expect(search.retries, 0);

  await open(failed(OnlineFailureKind.rateLimited));
  await snap('results-429-no-end');

  await open(failed(OnlineFailureKind.invalidOutput));
  await snap('results-invalid');
}

const _topKindsFirst = [
  OnlineCard(
    kind: OnlineCardKind.track,
    id: 'k1',
    title: 'Blinding Lights',
    artist: 'The Weeknd',
    subtitle: 'After Hours',
    webUrl: 'https://music.audius.co/k1',
  ),
  OnlineCard(
    kind: OnlineCardKind.track,
    id: 'k2',
    title: 'Shape of You',
    webUrl: 'https://music.audius.co/k2',
  ),
  OnlineCard(
    kind: OnlineCardKind.album,
    id: 'k3',
    title: '÷ (Divide)',
    artist: 'Ed Sheeran',
    webUrl: 'https://music.audius.co/k3',
  ),
];

const _topKindsSecond = [
  OnlineCard(
    kind: OnlineCardKind.playlist,
    id: 'k4',
    title: "Today's Top Hits",
    webUrl: 'https://music.audius.co/k4',
  ),
  OnlineCard(
    kind: OnlineCardKind.artist,
    id: 'k5',
    title: 'Taylor Swift',
    webUrl: 'https://music.audius.co/k5',
  ),
  // No link to copy, but the source declares `album`, so its page still
  // opens and the buttons stay. A card with no page (no buttons) is covered
  // by top_result_card_test.dart.
  OnlineCard(kind: OnlineCardKind.album, id: 'k6', title: 'Midnights'),
];

/// Opens the results page whose top section holds [cards]; the source
/// declares album, playlist and artist pages and every link is copyable.
Future<void> _openTopKinds(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
  List<OnlineCard> cards,
) async {
  final view = SearchResults(
    sections: [
      PageSection(title: 'Top result', layout: SectionLayout.top, cards: cards),
    ],
    pagingSection: 0,
    rowsLoaded: 0,
    paging: const PagingIdle(),
  );
  final h = await pumpOnline(
    tester,
    location: resultsLocation,
    width: shell.size.width,
    brightness: b,
    search: FakeSearch(view, searchKey),
    overrides: [
      ...resultsOverrides(FakePlay()),
      copyableLinkProvider.overrideWith((ref, key) async => true),
    ],
  );
  h.container
      .read(testCapabilities.notifier)
      .set(const OnlineCapabilities(album: true, artist: true, playlist: true));
  await tester.pumpAndSettle();
  await fitWindow(tester, shell);
}

PagingFailed _pagingFailed() => pagingFailed(OnlineFailureKind.server);

Future<FakeSearch> _openResultsPageWithClock(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
  TestClock clock,
) => _openResultsPage(
  tester,
  shell,
  b,
  failed(
    OnlineFailureKind.rateLimited,
    retryAt: clock.now.add(const Duration(minutes: 1)),
    span: const Duration(minutes: 1),
  ),
  clock: clock,
);

Future<void> _largeTextStates(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  await _openResultsPage(tester, shell, b, resultsOf(rows: 12), textScale: 2);
  await saveShot(tester, shell, b, 'results-200-percent-text');

  await _openResultsPage(
    tester,
    shell,
    b,
    failed(OnlineFailureKind.needsConfig, fields: ['API key', 'Region']),
    textScale: 2,
  );
  await saveShot(tester, shell, b, 'results-200-percent-text-band');
}

// ---------------------------------------------------------------------------
// Search root (no live place until the online root page uses it)

/// The root body in a page frame: a header and the body below it.
Widget _rootFrame(BuildContext _) => Column(
  children: const [
    PageHeader(title: 'Audius', shellActions: false),
    Expanded(child: OnlineSearchRoot(installId: sourceId)),
  ],
);

Future<void> _rootStates(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  Future<void> open({
    List<String> history = const [],
    List<String> missing = const [],
  }) async {
    await pumpOnline(
      tester,
      location: '/online',
      width: shell.size.width,
      brightness: b,
      history: history,
      configMissing: missing,
      rootBody: _rootFrame,
    );
    await fitWindow(tester, shell);
  }

  await open(history: _recent);
  expect(find.text('Blinding Lights'), findsOneWidget);
  await saveShot(tester, shell, b, 'root-history');

  await open();
  await saveShot(tester, shell, b, 'root-empty-history');

  await open(history: _recent, missing: ['API key']);
  expect(pluginSettings, findsOneWidget);
  await saveShot(tester, shell, b, 'root-needs-config');
}

// ---------------------------------------------------------------------------
// F3: the needs-config icon in the real app router

/// The results page of a source whose required setting is empty, inside the
/// real app (router, shell, plugin page route). Tapping the strip's icon opens
/// the plugin's page; the system Back returns to the results.
Future<void> _openPluginSettingsAndBack(WidgetTester tester) async {
  final semantics = tester.ensureSemantics();
  final container = await pumpHilodyApp(
    tester,
    width: 412,
    height: 915,
    overrides: [
      // The tab is the real source root: it reads the sources list.
      installedPluginsProvider.overrideWith(
        (ref) => Stream.value([audiusInstalled()]),
      ),
      pluginRowsProvider.overrideWithValue(OnlineTestRows()),
      pluginActivityProvider.overrideWith(
        (ref) => Stream.value(const PluginActivitySnapshot()),
      ),
      pluginStreamingUnlockedProvider.overrideWithValue(true),
      pluginIconProvider.overrideWith((ref, id) async => null),
      onlineCapabilitiesProvider(sourceId).overrideWith((ref) => null),
      installedPluginProvider(sourceId).overrideWithValue(AsyncData(audius())),
      pluginConfigStatusProvider.overrideWith(
        (ref, id) => AsyncData(configStatus(missing: ['API key'])),
      ),
      onlineSourceSearchProvider.overrideWith2(
        (key) => FakeSearch(
          failed(OnlineFailureKind.needsConfig, fields: ['API key']),
          key,
        ),
      ),
      onlinePlayActionProvider.overrideWithValue(FakePlay()),
    ],
  );
  final router = container.read(routerProvider);
  String where() =>
      router.routerDelegate.currentConfiguration.last.matchedLocation;
  String whereWithQuery() {
    final config = router.routerDelegate.currentConfiguration;
    final top = config.last;
    return (top is ImperativeRouteMatch ? top.matches.uri : config.uri)
        .toString();
  }

  router.go('/online');
  await tester.pumpAndSettle();
  unawaited(router.push(OnlineLocations.results(sourceId, resultsQuery)));
  await tester.pumpAndSettle();
  final resultsPath = '/online/search/$sourceId/results';
  expect(where(), resultsPath);
  expect(find.byType(OnlineResultsPage), findsOneWidget);
  // The strip sits in the shell's merged semantics, so its label is not an
  // exact node label here: find the icon button itself.
  final openSettings = iconButton(KIcons.openInNew);
  expect(openSettings, findsOneWidget);

  await tester.tap(openSettings);
  await tester.pumpAndSettle();
  expect(whereWithQuery(), '/settings/plugins/p/$sourceId?section=config');

  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(where(), resultsPath);
  expect(find.byType(OnlineResultsPage), findsOneWidget);
  semantics.dispose();
}

// ---------------------------------------------------------------------------
// Cost of a tap

/// Records when `playTracks` is reached, counted from [clock]'s start.
class _TimedCommands implements PlaybackCommands {
  _TimedCommands(this.clock);

  final Stopwatch clock;
  int? reachedMicros;
  List<TrackId> ids = const [];
  int? startIndex = -1;

  @override
  Future<bool> playTracks(
    List<TrackId> tracks, {
    int? startIndex,
    bool shuffle = false,
    required PlayContext context,
  }) async {
    reachedMicros = clock.elapsedMicroseconds;
    ids = tracks;
    this.startIndex = startIndex;
    return true;
  }

  @override
  Future<void> playNext(List<TrackId> tracks) async {}

  @override
  Future<void> enqueue(List<TrackId> tracks) async {}

  @override
  Future<bool> appendTo(PlayContext owner, List<TrackId> tracks) async => true;
}

const _titles = [
  'Blinding Lights',
  'Shape of You',
  'Levitating',
  'Save Your Tears',
  'Starboy',
];

/// One scripted `search` page: [perPage] list rows with artist, duration and a
/// cover on a host the plugin's manifest allows (the writer's worst case).
RunOk _page(String prefix, int page, int perPage, {String? next}) => RunOk(
  jsonEncode({
    'sections': [
      {
        'layout': 'list',
        'items': [
          for (var i = 0; i < perPage; i++)
            {
              'id': '$prefix-${page * perPage + i}',
              'title': _titles[(page * perPage + i) % _titles.length],
              'artist': 'The Weeknd',
              'durationMs': 200000,
              'artworkUrl':
                  'https://cdn.example.com/c/$prefix-${page * perPage + i}.jpg',
            },
        ],
      },
    ],
    'next': ?next,
  }),
);

/// Loads [rows] results through the real search controller over a scripted
/// runner (20 per page), then times the tap on row 2 from the call to
/// `playTracks`, on a file database behind the background isolate. Median of
/// three runs; every run writes new tracks. Prints `MEASURE` lines.
Future<void> _measure(int rows) async {
  const perPage = 20;
  // Under the system temp folder, never the app's own cache.
  final work = await Directory.systemTemp.createTemp('online-search-measure');
  final db = AppDatabase.file(File('${work.path}/hilody.db'));
  addTearDown(() async {
    await db.close();
    await work.delete(recursive: true);
  });
  final plugins = PluginRows(db);
  final installId = testInstallId();
  await installStreaming(plugins);
  final writer = OnlineTrackWriter(
    db,
    plugins,
    configOf(db, plugins),
    storageOf(db),
  );
  // Opens the database and warms the statements outside the timing.
  await writer.upsertCards(installId, [track('warm-up')]);

  final totalsMs = <double>[];
  final writeMs = <double>[];
  var window = 0;
  for (var run = 0; run < 3; run++) {
    final prefix = 'm$rows-$run';
    final pages = rows ~/ perPage;
    final runner = FakePluginRunner()
      ..answerInOrder(installId, 'music.search', [
        for (var p = 0; p < pages; p++)
          _page(prefix, p, perPage, next: p + 1 < pages ? 'n${p + 1}' : null),
      ]);
    final container = ProviderContainer(
      overrides: [
        // The search watches the source's web session, which is a setting.
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        streamingRunClientProvider.overrideWithValue(
          StreamingRunClient(runner, run: <R>(f) async => f()),
        ),
      ],
    );
    addTearDown(container.dispose);
    final key = (installId: installId, query: 'Blinding Lights');
    final sub = container.listen(onlineSourceSearchProvider(key), (_, _) {});
    addTearDown(sub.close);

    Future<SearchResults> settled(bool Function(SearchResults) done) async {
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (DateTime.now().isBefore(deadline)) {
        final v = container.read(onlineSourceSearchProvider(key));
        if (v is SearchResults && done(v)) return v;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      throw TestFailure('the scripted search did not reach $rows rows');
    }

    var view = await settled((v) => v.paging is PagingIdle);
    while (view.rowsLoaded < rows) {
      final before = view.rowsLoaded;
      container.read(onlineSourceSearchProvider(key).notifier).loadMore();
      view = await settled(
        (v) => v.paging is PagingIdle && v.rowsLoaded > before,
      );
    }
    final cards = playQueueCards(view.sections);
    expect(cards.length, rows);

    final clock = Stopwatch()..start();
    final commands = _TimedCommands(clock);
    final action = OnlinePlayAction(
      writer: writer,
      requests: container.read(playRequestsProvider.notifier),
      commands: commands,
    );
    var upsertedAt = 0;
    final result = await action.playFrom(
      installId,
      'Audius',
      cards,
      1,
      onUpserted: (_) => upsertedAt = clock.elapsedMicroseconds,
    );
    expect(result, OnlinePlayResult.played);
    final expected = playWindow(cards, 1);
    window = expected.items.length;
    expect(commands.ids.length, window);
    expect(commands.startIndex, expected.index);
    totalsMs.add(commands.reachedMicros! / 1000);
    writeMs.add(upsertedAt / 1000);
  }
  totalsMs.sort();
  writeMs.sort();
  final median = totalsMs[1];
  // ignore: avoid_print
  print(
    'MEASURE rows=$rows window=$window tap_to_playTracks_ms='
    '${median.toStringAsFixed(1)} upsert_ms=${writeMs[1].toStringAsFixed(1)} '
    'runs_ms=${totalsMs.map((e) => e.toStringAsFixed(1)).join(',')} '
    'platform=${Platform.operatingSystem} over_400ms=${median > 400}',
  );
}

// ---------------------------------------------------------------------------
// Live path

/// Adds the served plugins repository and installs Audius through the same
/// calls as the plugin store's Cài button; returns the install id.
Future<String> _installAudius(ProviderContainer c) async {
  final services = c.read(pluginServicesProvider);
  final added = await services.repos.add(_servedRepository);
  final int repoId;
  switch (added) {
    case RepoAdded(repoId: final id):
      repoId = id;
    case RepoAddFailed(error: RepoError.duplicate):
      final row = await c
          .read(pluginRepoRowsProvider)
          .byUrl(canonicalRepoUrl(_servedRepository)!);
      repoId = row!.id;
    case RepoAddFailed(:final error):
      throw TestFailure(
        'repository $_servedRepository refused ($error); is '
        '`python3 -m http.server 8765` running in the plugins clone?',
      );
  }
  final prepared = await services.held.prepareFromRepo(repoId, 'audius').result;
  final held = switch (prepared) {
    Ok(:final value) => value,
    Err(:final error) => throw TestFailure('Audius package not ready: $error'),
  };
  final installed = await c
      .read(pluginActionsProvider)
      .installer
      .install(held.token);
  if (installed is! Installed) {
    throw TestFailure('Audius install ended as ${installed.runtimeType}');
  }
  return held.installId;
}

Future<int> _count(AppDatabase db, String sql) async =>
    (await db.customSelect(sql).getSingle()).read<int>('c');

/// The real app, the real Audius plugin and runner, the real network:
/// search, tap the second row, then check what was written and queued. The
/// `Unplayable(remote)` skip that follows (no stream resolver yet) is
/// recorded, not asserted.
Future<void> _livePath(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = desktopShell.size;
  addTearDown(tester.view.reset);
  final app = await startHilody(tester);
  final c = app.container;
  final installId = await _installAudius(c);
  final db = c.read(appDatabaseProvider);
  final router = c.read(routerProvider);
  const query = 'Blinding Lights';
  final key = (installId: installId, query: query);

  router.go('/online');
  await tester.pumpAndSettle();
  unawaited(router.push(OnlineLocations.input(installId)));
  await tester.pumpAndSettle();
  unawaited(router.push(OnlineLocations.results(installId, query)));
  await app.pumpUntil(
    () {
      final v = c.read(onlineSourceSearchProvider(key));
      if (v is SearchFailed) {
        throw TestFailure('live search failed: ${v.failure.kind.name}');
      }
      return find.byType(OnlineCardRow).evaluate().length >= 2;
    },
    what: 'Audius results for "$query"',
    timeout: const Duration(seconds: 60),
  );
  await saveShot(tester, desktopShell, Brightness.light, 'live-results');

  final view = c.read(onlineSourceSearchProvider(key)) as SearchResults;
  // "Tất cả" queues what it shows: the top result, then its songs.
  final overview = resultOverview(view.sections);
  final queue = playQueueCards([
    ...overview.top,
    PageSection(
      layout: SectionLayout.list,
      cards: overview.parts[ResultKind.songs] ?? const [],
    ),
  ]);
  final row = find.byType(OnlineCardRow).at(1);
  final tapped = tester.widget<OnlineCardRow>(row).card;
  final window = playWindow(queue, indexOfCard(queue, tapped));
  final tracksBefore = await _count(
    db,
    "SELECT COUNT(*) AS c FROM tracks t JOIN sources s ON s.id = t.source_id "
    "WHERE s.root = '$installId'",
  );
  expect(tracksBefore, 0);

  final started = Stopwatch()..start();
  await tester.tap(row);
  await app.pumpUntil(
    () async =>
        (await readQueue(db, shuffled: false)).length == window.items.length,
    what: 'the queue holding ${window.items.length} entries',
    timeout: const Duration(seconds: 30),
  );
  final tapToQueueMs = started.elapsedMilliseconds;

  final written = await _count(
    db,
    "SELECT COUNT(*) AS c FROM tracks t JOIN sources s ON s.id = t.source_id "
    "WHERE s.root = '$installId'",
  );
  expect(written, window.items.length);
  final entries = await readQueue(db, shuffled: false);
  final playedIds = c.read(playedIdsProvider(SearchListKey(key)));
  expect(entries[window.index].trackId, playedIds[tapped.id]!.value);

  // Playback has no stream resolver for a plugin source yet: it skips the
  // rows as Unplayable(remote). Give it a moment and report where it is.
  await tester.pump(const Duration(seconds: 3));
  final now = c.read(nowPlayingProvider).value;
  await saveShot(tester, desktopShell, Brightness.light, 'live-after-tap');
  // ignore: avoid_print
  print(
    'MEASURE live rows=${queue.length} window=${window.items.length} '
    'tap_to_queue_ms=$tapToQueueMs start_index=${window.index} '
    'queue_entries=${entries.length} tracks_written=$written '
    'now_playing_index=${now?.index} now_playing_length=${now?.length} '
    'has_track=${now?.hasTrack} (a skip from Unplayable(remote) is expected)',
  );
}
