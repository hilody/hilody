import 'dart:async';

import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../test/lyrics/support/fake_plugin_runner.dart';
import '../../test/online/ui/online_ui_support.dart' show sourceId;
import 'online_source_page_data.dart';

/// How the scripted source behaves in one check.
enum PageVariant {
  /// Four tabs; everything answers.
  normal,

  /// `home` is rate limited (429).
  homeRateLimited,

  /// `home` finds no network.
  offline,

  /// `home` fails with a server error.
  serverDown,

  /// Tab 1 is rate limited.
  tabRateLimited,

  /// Tab 3 answers with nothing.
  emptyTab,

  /// Tab 1 loads once; every later run (refresh) fails.
  refreshFails,

  /// The second page of tab 2 fails.
  nextFails,

  /// The lazy section of tab 1 fails.
  lazyFails,

  /// The lazy section waits until [PageRig.releaseLazy].
  lazyHeld,

  /// The source has no `home`.
  searchOnly,

  /// `home` is one page: no tab bar.
  singlePage,

  /// `home` lists ten tabs with long titles: the bar overflows.
  manyTabs,

  /// `home` answers with data the page cannot read.
  homeInvalid,
}

const _latency = Duration(milliseconds: 80);

RunScriptError _error(RunErrorKind kind, {Duration? retryAfter}) =>
    RunScriptError(
      kind,
      'scripted',
      retryAfter: retryAfter,
      fetchFailure: kind == RunErrorKind.network
          ? const FetchFailureInfo(kind: FetchFailureKind.network)
          : null,
    );

Future<RunOutcome> _after(RunOutcome o, [Duration d = _latency]) =>
    Future<RunOutcome>.delayed(d, () => o);

/// The runner of one [variant]; [lazyGate] holds the lazy section.
FakePluginRunner scriptedRunner(PageVariant v, Completer<void>? lazyGate) {
  final r = FakePluginRunner();
  RunOutcome? whole(PageVariant failing, RunErrorKind kind, {Duration? wait}) =>
      v == failing ? _error(kind, retryAfter: wait) : null;
  r.on(
    sourceId,
    'music.home',
    (_, _) => _after(
      whole(
            PageVariant.homeRateLimited,
            RunErrorKind.rateLimited,
            wait: const Duration(seconds: 45),
          ) ??
          whole(PageVariant.offline, RunErrorKind.network) ??
          whole(PageVariant.serverDown, RunErrorKind.server) ??
          whole(PageVariant.homeInvalid, RunErrorKind.invalidResponse) ??
          RunOk(switch (v) {
            PageVariant.singlePage => homePageJson,
            PageVariant.manyTabs => manyTabsJson,
            _ => homeTabsJson,
          }),
    ),
  );
  final tab1 = RunOk(sectionsTabJson);
  if (v == PageVariant.refreshFails) {
    r.answerInOrder(sourceId, 'tab1', [tab1, _error(RunErrorKind.server)]);
  } else {
    r.on(
      sourceId,
      'tab1',
      (_, _) => _after(
        v == PageVariant.tabRateLimited
            ? _error(
                RunErrorKind.rateLimited,
                retryAfter: const Duration(seconds: 45),
              )
            : tab1,
      ),
    );
  }
  r.on(sourceId, 'tab2', (req, _) {
    final next = (req.input as Map?)?['next'];
    if (next != null && v == PageVariant.nextFails) {
      return _after(_error(RunErrorKind.server));
    }
    return _after(RunOk(rankedPageJson(next == null ? 0 : 1)));
  });
  r.on(
    sourceId,
    'tab3',
    (_, _) => _after(
      RunOk(v == PageVariant.emptyTab ? emptyTabJson : playlistsTabJson),
    ),
  );
  r.on(sourceId, 'tab4', (_, _) => _after(_error(RunErrorKind.server)));
  r.on(sourceId, 'more', (_, _) async {
    await lazyGate?.future;
    if (v == PageVariant.lazyFails) return _error(RunErrorKind.server);
    return _after(RunOk(lazySectionJson));
  });
  return r;
}
