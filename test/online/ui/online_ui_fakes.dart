import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/state/search/suggest_controller.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_values.dart';
import 'package:hilody/src/plugins/domain/config/config_field.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugins/domain/plugin_test_support.dart';
import '../../screens/plugins/support/page_fixtures.dart';

const sourceId = 'id-demo';
const stubText = 'online stub page';

/// What the fake plugin offers; null until a test sets it (row not loaded).
final testCapabilities =
    NotifierProvider<TestCapabilities, OnlineCapabilities?>(
      TestCapabilities.new,
    );

class TestCapabilities extends Notifier<OnlineCapabilities?> {
  @override
  OnlineCapabilities? build() => const OnlineCapabilities(autocomplete: true);

  void set(OnlineCapabilities? v) => state = v;
}

/// Stand-ins for the plugin pages the failure strips lead to.
List<RouteBase> pluginPageRoutes() => [
  GoRoute(
    path: '/settings/plugins',
    builder: (_, _) => const Text('plugin store'),
    routes: [
      GoRoute(
        path: 'p/:id',
        builder: (_, s) => Text('plugin page ${s.pathParameters['id']}'),
      ),
    ],
  ),
];

/// What the plugin's config status answers; a test changes it with [set].
final testConfigStatus =
    NotifierProvider<TestConfigStatus, AsyncValue<PluginConfigStatus?>>(
      TestConfigStatus.new,
    );

class TestConfigStatus extends Notifier<AsyncValue<PluginConfigStatus?>> {
  TestConfigStatus([PluginConfigStatus? initial]) : _initial = initial;

  final PluginConfigStatus? _initial;

  @override
  AsyncValue<PluginConfigStatus?> build() =>
      AsyncData(_initial ?? configStatus());

  void set(AsyncValue<PluginConfigStatus?> v) => state = v;
}

/// The status of the test plugin: ready when [missing] is empty. [data] lets
/// a test show a settings change.
PluginConfigStatus configStatus({
  List<String> missing = const [],
  PluginConfigData data = const PluginConfigData(),
}) => PluginConfigStatus(
  row: audius(),
  manifest: null,
  data: data,
  missingRequired: [
    for (final t in missing) InputField(key: t, title: t, required: true),
  ],
);

/// A [SuggestController] that records its calls and answers [answers] for
/// any non-blank text.
class FakeSuggest extends SuggestController {
  FakeSuggest([this.answers = const []]) : super(sourceId);

  List<String> answers;
  final typedLog = <String>[];
  int submits = 0;

  @override
  List<String> build() => const [];

  @override
  void typed(String text) {
    typedLog.add(text);
    state = text.trim().isEmpty ? const [] : answers;
  }

  @override
  void submitted() => submits++;
}

/// Manifests by install id for the sources list; every source parses and
/// offers search and stream.
class OnlineTestRows extends Fake implements PluginRows {
  OnlineTestRows([Map<String, Object?>? script])
    : _script = script ?? {'music.search': 's.js', 'music.stream': 't.js'};

  final Map<String, Object?> _script;

  @override
  PluginManifest? manifestOf(PluginRow row) =>
      parseOk(streamingManifest(script: _script));
}

/// The fake source as an installed row (install id [sourceId]).
PluginRow audiusInstalled() => audius().copyWith(installId: sourceId);

PluginRow audius() => pageRow(name: 'Audius', kind: 'streaming');
