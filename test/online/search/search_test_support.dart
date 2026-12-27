import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:logging/logging.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import '../../support/memory_settings_store.dart';

const install = 'inst';

/// A `search` answer: `top` / `list` / `shelf` sections of `(id, title)`.
RunOk pageJson({
  List<(String, String)> top = const [],
  List<(String, String)> list = const [],
  List<(String, String)> shelf = const [],
  String? next,
}) {
  Map<String, Object?> section(String layout, List<(String, String)> cards) => {
    'layout': layout,
    'items': [
      for (final (id, title) in cards)
        {'id': id, 'title': title, 'artist': 'Artist'},
    ],
  };
  if (top.isEmpty && list.isEmpty && shelf.isEmpty) {
    return RunOk(jsonEncode({'items': []}));
  }
  return RunOk(
    jsonEncode({
      'sections': [
        if (top.isNotEmpty) section('top', top),
        if (list.isNotEmpty) section('list', list),
        if (shelf.isNotEmpty) section('shelf', shelf),
      ],
      'next': ?next,
    }),
  );
}

List<(String, String)> songs(Iterable<int> ids) => [
  for (final i in ids) ('s$i', 'Song $i'),
];

OnlineCard card(String id, [OnlineCardKind kind = OnlineCardKind.track]) =>
    OnlineCard(kind: kind, id: id, title: 'Blinding Lights $id');

PageSection section(SectionLayout layout, Iterable<OnlineCard> cards) =>
    PageSection(layout: layout, cards: cards.toList());

/// A real client over a fake runner (no isolate).
StreamingRunClient clientOver(FakePluginRunner runner) =>
    StreamingRunClient(runner, run: <R>(f) async => f());

ProviderContainer containerOver(
  FakePluginRunner runner, {
  List<Override> overrides = const [],
  StreamingRunClient? client,
}) {
  final c = ProviderContainer(
    overrides: [
      streamingRunClientProvider.overrideWithValue(
        client ?? clientOver(runner),
      ),
      // The search follows the web sign-in, which is a setting.
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      deviceIdProvider.overrideWithValue('test-device'),
      ...overrides,
    ],
  );
  addTearDown(c.dispose);
  return c;
}

/// Records every log line while a test runs.
List<LogRecord> captureLogs() {
  final records = <LogRecord>[];
  final old = Logger.root.level;
  Logger.root.level = Level.ALL;
  final sub = Logger.root.onRecord.listen(records.add);
  addTearDown(() {
    sub.cancel();
    Logger.root.level = old;
  });
  return records;
}

String flat(List<LogRecord> logs) =>
    logs.map((r) => '${r.message} ${r.error} ${r.stackTrace}').join('\n');

Future<void> settle() => pumpEventQueue();
