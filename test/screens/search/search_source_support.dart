import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/source/source_list.dart';
import 'package:hilody/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/source/online_sources_provider.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/platform/domain/settings_store.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;

import '../../lyrics/support/fake_plugin_runner.dart';
import '../../online/search/search_test_support.dart' show clientOver;
import '../../online/ui/online_ui_fakes.dart' show audiusInstalled;
import '../../support/memory_settings_store.dart';
import 'search_test_support.dart';

const youtube = 'yt';
const audius = 'au';

/// The sources that can play, as a test changes them.
final testPlaying = NotifierProvider<TestPlaying, Map<String, String>>(
  TestPlaying.new,
);

class TestPlaying extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => {youtube: 'YouTube', audius: 'Audius'};

  void set(Map<String, String> sources) => state = sources;
}

/// The settings status of Audius, as a test changes it.
final testConfig = NotifierProvider<TestConfig, PluginConfigStatus?>(
  TestConfig.new,
);

class TestConfig extends Notifier<PluginConfigStatus?> {
  @override
  PluginConfigStatus? build() => null;

  void set(PluginConfigStatus status) => state = status;
}

/// The manifest's `webPage` of Audius; YouTube names none.
final _pages = {audius: Uri.parse('https://www.audius.co/')};

SourceRowData _row(String id, String name) => SourceRowData(
  webPage: _pages[id],
  installId: id,
  name: name,
  capabilities: null,
  locked: false,
  pinned: false,
  usedAt: null,
  isCurrent: false,
  broken: false,
);

List<Override> _sourceOverrides(FakePluginRunner runner) => [
  playingSourcesProvider.overrideWith(
    (ref) => AsyncData([
      for (final MapEntry(:key, :value) in ref.watch(testPlaying).entries)
        _row(key, value),
    ]),
  ),
  streamingRunClientProvider.overrideWithValue(clientOver(runner)),
  pluginIconProvider.overrideWith((ref, id) async => null),
  pluginConfigStatusProvider.overrideWith(
    (ref, id) => AsyncData(id == audius ? ref.watch(testConfig) : null),
  ),
  onlineSourceLockedProvider.overrideWith((ref, id) => false),
  for (final id in [youtube, audius]) ...[
    installedPluginProvider(
      id,
    ).overrideWithValue(AsyncData(audiusInstalled().copyWith(installId: id))),
    onlineCapabilitiesProvider(id)
        .overrideWithValue(const OnlineCapabilities(album: true)),
  ],
  onlineFavoriteLocatorsProvider.overrideWith(
    (ref, id) => Stream.value(const <String>{}),
  ),
];

/// A settings store that already holds [place] as the chosen one.
Future<MemorySettingsStore> storedPlace(String place) async {
  final store = MemorySettingsStore();
  await store.write('search.place', place);
  return store;
}

/// The app at `/search` with the fake sources; [place] is the stored one.
Future<(SearchHost, FakePluginRunner)> pumpSourceSearch(
  WidgetTester tester, {
  String? place = 'plugin:$youtube',
  SettingsStore? settings,
  double width = 412,
  int songs = 3,
  RunOutcome? answer,
  List<Override> overrides = const [],
}) async {
  final runner = FakePluginRunner();
  for (final id in [youtube, audius]) {
    runner.answer(id, 'music.search', answer ?? sourceAnswer());
    // An opened album shows its error and stays; a plugin without the script
    // would count as gone and its page would leave.
    runner.answer(
      id,
      'music.album',
      const RunScriptError(RunErrorKind.server, 'm'),
    );
  }
  final host = await pumpSearch(
    tester,
    width: width,
    songs: songs,
    settings: settings ?? (place == null ? null : await storedPlace(place)),
    overrides: [..._sourceOverrides(runner), ...overrides],
  );
  return (host, runner);
}

Map<String, Object?> _item(String id, String title, [String? kind]) => {
  'id': id,
  'title': title,
  'artist': 'Ed Sheeran',
  'kind': ?kind,
};

/// A list of [rows] songs, then a shelf of [albums]. The source has its own
/// filter for albums.
RunOk sourceAnswer({int rows = 3, int albums = 1, String title = 'Shivers'}) =>
    RunOk(
      jsonEncode({
        'sections': [
          {
            'layout': 'list',
            'items': [for (var i = 0; i < rows; i++) _item('s$i', '$title $i')],
          },
          {
            'layout': 'shelf',
            'title': 'Albums',
            'items': [
              for (var i = 0; i < albums; i++)
                _item('al$i', 'Divide $i', 'album'),
            ],
          },
        ],
        'filters': [
          {'title': 'Albums', 'input': 'albums', 'kind': 'album'},
        ],
      }),
    );
