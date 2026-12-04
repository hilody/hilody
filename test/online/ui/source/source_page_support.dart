import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/contract/script_call.dart';
import 'package:kanaru/src/online/state/browse/browse_key.dart';
import 'package:kanaru/src/online/state/browse/source_page_controller.dart';
import 'package:kanaru/src/online/state/browse/source_page_state.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart'
    show PagingIdle, PagingState;
import 'package:kanaru/src/online/ui/source/tab_page.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../results_test_support.dart';

export '../results_test_support.dart'
    show FakePlay, albumCard, artistCard, playlistCard, song, songs, topSong;

const BrowseKey pageKey = (
  installId: 'audius',
  installedAt: 1,
  packageSha256: 'sha',
);

/// A source page that shows what a test gives it and records what the tab
/// asks of it.
class FakePage extends SourcePageController {
  FakePage(this.initial) : super(pageKey);

  final SourcePageState initial;
  final lazyAsked = <int>[];
  final lazyDropped = <int>[];
  int retries = 0;
  int loadMores = 0;

  /// The tab each retry / load-more named (`null` = the selected one).
  final retryTabs = <int?>[];
  final loadMoreTabs = <int?>[];

  @override
  SourcePageState build() => initial;

  @override
  void requestLazy(int tab, int section) => lazyAsked.add(section);

  @override
  void dropLazy(int tab, int section) => lazyDropped.add(section);

  @override
  void retry([int? tab]) {
    retries++;
    retryTabs.add(tab);
  }

  @override
  void loadMore([int? tab]) {
    loadMores++;
    loadMoreTabs.add(tab);
  }

  void emit(TabState tab) => state = (state as SourcePageReady).withTab(0, tab);
}

/// A play action that also remembers the shuffle flag.
class BrowsePlay extends FakePlay {
  final shuffles = <bool>[];

  @override
  Future<OnlinePlayResult> playFrom(
    String installId,
    String sourceName,
    List<OnlineCard> cards,
    int tapped, {
    bool shuffle = false,
    void Function(Map<String, TrackId> idsByCard)? onUpserted,
  }) {
    shuffles.add(shuffle);
    return super.playFrom(
      installId,
      sourceName,
      cards,
      tapped,
      shuffle: shuffle,
      onUpserted: onUpserted,
    );
  }
}

SourcePageReady readyPage(TabState state, {String? title = 'Trending'}) =>
    SourcePageReady(
      tabs: [TabEntry(title: title, state: state)],
      selected: 0,
      singlePage: title == null,
    );

/// A page of two tabs, [selected] the one shown; a [TabPage] mounted at the
/// other index is a neighbour the pager keeps built.
SourcePageReady twoTabPage(
  TabState first,
  TabState second, {
  int selected = 0,
}) => SourcePageReady(
  tabs: [
    TabEntry(title: 'Trending', state: first),
    TabEntry(title: 'New', state: second),
  ],
  selected: selected,
  singlePage: false,
);

TabLoaded loadedSections(
  List<PageSection> sections, {
  Map<int, LazyState> lazy = const {},
}) => TabLoaded(content: TabSections(sections), rowsLoaded: 0, lazy: lazy);

TabLoaded loadedFlat(
  List<OnlineCard> cards, {
  bool ranked = false,
  String? next,
  PagingState paging = const PagingIdle(),
}) => TabLoaded(
  content: TabFlat(cards, ranked: ranked),
  next: next,
  rowsLoaded: cards.length,
  paging: paging,
);

PageSection listSection(String title, int n, {bool ranked = false}) =>
    PageSection(
      title: title,
      layout: SectionLayout.list,
      cards: songs(n, prefix: title),
      ranked: ranked,
    );

PageSection lazySection(String title, {SectionLayout? layout}) => PageSection(
  title: title,
  layout: layout ?? SectionLayout.list,
  cards: const [],
  lazy: const ScriptCall(installId: 'audius', script: 'lazy.js', input: ''),
);

/// Pumps one [TabPage] in a window of [width] x [height].
Future<FakePage> pumpTab(
  WidgetTester tester,
  SourcePageState initial, {
  double width = 412,
  double height = 800,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool disableAnimations = false,
  BrowsePlay? play,
  int index = 0,
  Color? seed,
  math.Random? random,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final page = FakePage(initial);
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      sourcePageProvider(pageKey).overrideWith(() => page),
      onlinePlayActionProvider.overrideWithValue(play ?? BrowsePlay()),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: seed == null
            ? buildKanaruTheme(brightness: brightness)
            : buildKanaruTheme(brightness: brightness, seed: seed),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: TabPage(
            pageKey: pageKey,
            index: index,
            sourceName: 'Audius',
            random: random,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return page;
}
