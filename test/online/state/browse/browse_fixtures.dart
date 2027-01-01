import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/home_answer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/contract/script_call.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';

import '../../ui/online_ui_support.dart' show sourceId;

/// The key of the test plugin's row (`pageRow` of the plugin fixtures).
const browseKey = (
  installId: sourceId,
  installedAt: 1762041600000,
  packageSha256:
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
);

final browseScripts = DeclaredScripts(sourceId, {
  'music.home': 'home.js',
  'music.search': 'search.js',
  'tab1': 'tab1.js',
  'tab2': 'tab2.js',
  'more': 'more.js',
});

ScriptCall call(String script, [String input = '']) =>
    ScriptCall(installId: sourceId, script: script, input: input);

OnlineCard track(String id) => OnlineCard(
  kind: OnlineCardKind.track,
  id: id,
  title: 'Song $id',
  artist: 'The Weeknd',
);

OnlineCard album(String id) =>
    OnlineCard(kind: OnlineCardKind.album, id: id, title: 'Album $id');

/// A flat page of tracks `ids`.
OnlinePage flatPage(List<String> ids, {String? next, bool ranked = false}) =>
    OnlinePage(
      flat: true,
      next: next,
      sections: [
        if (ids.isNotEmpty)
          PageSection(
            layout: SectionLayout.list,
            cards: [for (final id in ids) track(id)],
            ranked: ranked,
          ),
      ],
    );

/// A page of [n] lazy list sections.
OnlinePage lazyPage(int n) => OnlinePage(
  sections: [
    for (var i = 0; i < n; i++)
      PageSection(
        layout: SectionLayout.list,
        cards: const [],
        lazy: call('more', 's$i'),
      ),
  ],
);

OnlinePage sectionPage(List<PageSection> sections) =>
    OnlinePage(sections: sections);

OnlineResult<PageRead> pageOk(OnlinePage page) => OnlineOk(PageRead(page));

OnlineResult<HomeRead> homeTabs(List<String> titles) => OnlineOk(
  HomeRead(
    HomeTabs([
      for (var i = 0; i < titles.length; i++)
        OnlineTab(title: titles[i], call: call('tab${i + 1}', titles[i])),
    ]),
  ),
);

OnlineResult<HomeRead> homePage(OnlinePage page) =>
    OnlineOk(HomeRead(HomePage(page)));

OnlineFailed<T> failed<T>(
  OnlineFailureKind kind, {
  Duration? retryAfter,
  DateTime? until,
  List<String> fields = const [],
}) => OnlineFailed(
  OnlineFailure(
    kind,
    retryAfter: retryAfter,
    until: until,
    fieldTitles: fields,
  ),
);
