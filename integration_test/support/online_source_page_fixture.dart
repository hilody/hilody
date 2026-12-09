import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/run/online_browse_client.dart';
import 'package:kanaru/src/online/state/online_browse_providers.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/online_root/online_source_root.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/plugins/state/plugin_run_provider.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/lyrics/support/fake_plugin_runner.dart';
import '../../test/online/ui/online_ui_support.dart';
import '../../test/online/ui/source/source_page_support.dart' show BrowsePlay;
import '../../test/support/memory_settings_store.dart';
import 'online_search_shots.dart';
import 'online_source_page_data.dart';
import 'online_source_page_runner.dart';

export 'online_source_page_runner.dart' show PageVariant, scriptedRunner;

/// Where the page's own windows, runner and play recorder are.
class PageRig {
  PageRig(this.h, this.runner, this.play, this.settings, this._lazyGate);

  final OnlineHarness h;
  final FakePluginRunner runner;
  final BrowsePlay play;
  final MemorySettingsStore settings;
  final Completer<void>? _lazyGate;

  /// Lets a held lazy section answer.
  void releaseLazy() {
    final gate = _lazyGate;
    if (gate != null && !gate.isCompleted) gate.complete();
  }

  int runs(String script) => runner.callsOf(sourceId, script);
}

Widget _root(BuildContext _) => const PageHeaderScope(
  trailing: [],
  rootTrailing: [],
  child: OnlineSourceRoot(),
);

/// Opens the Trực tuyến root of the scripted source on [shell]. A second
/// call with the same [settings] is a restart of the app.
Future<PageRig> openSourcePage(
  WidgetTester tester,
  ShotShell shell,
  Brightness b, {
  PageVariant variant = PageVariant.normal,
  MemorySettingsStore? settings,
  List<String> history = const [],
  List<String> configMissing = const [],
}) async {
  // Drops the tree of an earlier call, so its controllers go.
  await tester.pumpWidget(const SizedBox());
  final gate = variant == PageVariant.lazyHeld ? Completer<void>() : null;
  final runner = scriptedRunner(variant, gate);
  final play = BrowsePlay();
  final store = settings ?? MemorySettingsStore();
  final scripts = variant == PageVariant.searchOnly
      ? searchOnlyScripts
      : pageScripts;
  final h = await pumpOnline(
    tester,
    location: '/online',
    width: shell.size.width,
    brightness: b,
    rootBody: _root,
    settings: store,
    history: history,
    configMissing: configMissing,
    store: const {
      'plugins.streamingSlot': [sourceId],
    },
    rows: OnlineTestRows(scripts),
    overrides: [
      pluginRunnerProvider.overrideWithValue(runner),
      // No isolate: it needs the real event loop the widget binding owns.
      onlineBrowseClientProvider.overrideWith(
        (ref) => OnlineBrowseClient(
          runner,
          ref.watch(onlineRunQueueProvider),
          () async => <String>{},
          run: <R>(f) async => f(),
        ),
      ),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      onlinePlayActionProvider.overrideWithValue(play),
    ],
  );
  await fitWindow(tester, shell);
  return PageRig(h, runner, play, store, gate);
}
