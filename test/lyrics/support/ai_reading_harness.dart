import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart'
    show TestWidgetsFlutterBinding, pumpEventQueue;
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/reading/open_lyrics.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/translation/translation_engine_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/text/state/text_providers.dart';

import '../../plugins/data/store_test_support.dart';
import '../../plugins/domain/plugin_test_support.dart';
import '../translation/support/translation_harness.dart' show lyricsBoxProvider;
import '../translation/support/translation_test_support.dart' show sentLines;
import 'lyrics_harness.dart';
import 'online_lookup_rig.dart' show ManualTimer;

/// The reading the fake plugin gives [line].
String aiText(String line) => 'ai ${'a' * line.runes.length}';

/// Reads every sent line; a line in [unusable] is answered with no text.
RunOk romanized(PluginRunRequest request, {Set<String> unusable = const {}}) =>
    RunOk(
      jsonEncode([
        for (final line in sentLines(request))
          {'text': unusable.contains(line) ? '' : aiText(line)},
      ]),
    );

/// Shown lyrics, the debounce timer and the plugin clock under the test's
/// control over a real database and the fake runner. The on-device engine is
/// whatever [extra] gives.
class AiReadingHarness {
  AiReadingHarness({
    List<Override> extra = const [],
    bool dictionaries = false,
  }) {
    // The reading follows the app lifecycle.
    TestWidgetsFlutterBinding.ensureInitialized();
    h = LyricsHarness(
      extra: [
        trackLyricsProvider.overrideWith(
          (ref, id) => ref.watch(lyricsBoxProvider)[id] ?? const LyricsNone(),
        ),
        translationTimerProvider.overrideWithValue((after, run) {
          final timer = ManualTimer(after, run);
          timers.add(timer);
          return timer;
        }),
        pluginClockProvider.overrideWithValue(() => ++_clock),
        dictionariesPublishedProvider.overrideWithValue(dictionaries),
        ...extra,
      ],
    );
  }

  late final LyricsHarness h;
  final timers = <ManualTimer>[];
  int _clock = 0;

  ProviderContainer get c => h.container;
  AppDatabase get db => h.db;

  Future<void> dispose() => h.dispose();

  /// Installs (or revives) the AI plugin number [n] and returns what choosing
  /// it stores.
  Future<AiPluginChoice> install(
    int n, {
    bool romanize = true,
    int maxLines = 30,
  }) async {
    final (_, row) = await c
        .read(pluginRowsProvider)
        .installOrRevive(
          testInstallId(n),
          _draft(n, romanize: romanize, maxLines: maxLines),
          PluginSource.repo('https://r.example.com/p.json', 'repo$n'),
        );
    h.runner.on(row.installId, 'romanize.lines', (r, _) => romanized(r));
    return (installId: row.installId, installedAt: row.installedAt);
  }

  /// Points plugin [n] at a newer package, keeping the install.
  Future<void> update(int n) => c
      .read(pluginRowsProvider)
      .switchPackage(testInstallId(n), _draft(n, version: 2));

  PluginDraft _draft(
    int n, {
    bool romanize = true,
    int maxLines = 30,
    int version = 1,
  }) {
    final json = translateManifest((json) {
      final metadata = json['metadata']! as Map<String, Object?>;
      metadata['name'] = 'Plugin $n';
      metadata['usesAi'] = true;
      metadata['version'] = version;
      Map<String, Object?> select(String title) => {
        'title': title,
        'mode': 'select',
        'custom': true,
        'required': true,
        'options': [
          {'value': 'm1', 'title': 'M1'},
        ],
        'default': 'm1',
      };
      json['config'] = {
        'model': select('Model'),
        'style': select('Style'),
        'customInstruction': {'title': 'Note', 'mode': 'input'},
      };
      if (romanize) {
        json['script'] = {
          'translate.lines': 'translate.js',
          'romanize.lines': 'romanize.js',
        };
        json['romanize'] = {
          'languages': ['ja', 'ko', 'zh'],
          'maxLines': maxLines,
        };
      }
    });
    const js = 'function execute(i) { return i; }';
    return draftOf(
      packageOf(json, const {'src/translate.js': js, 'src/romanize.js': js}),
    );
  }

  /// The global source is the AI one, with [plugin] chosen.
  Future<void> useAi([AiPluginChoice? plugin]) async {
    await c
        .read(readingSourceProvider.notifier)
        .set(ReadingSourceMode.aiPlugin);
    await c.read(readingAiPluginProvider.notifier).set(plugin);
  }

  Future<TrackId> song(
    String locator,
    List<String> lines, {
    String? tag,
  }) async {
    final id = await h.addSongRow(locator);
    if (tag != null) {
      await (db.update(db.tracks)..where((t) => t.id.equals(id.value))).write(
        TracksCompanion(language: Value(tag)),
      );
    }
    show(id, lines);
    return id;
  }

  void show(TrackId id, List<String> lines, {bool searching = false}) =>
      c.read(lyricsBoxProvider.notifier).show(id, lines, searching: searching);

  /// What an open lyrics view does; close the subscription to close it.
  ProviderSubscription<void> open(TrackId id) =>
      c.listen(lyricsOpenMarkProvider((id, null)), (_, _) {});

  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await pumpEventQueue();
    }
  }

  /// Lets every armed debounce pass until nothing is left to do.
  Future<void> run() async {
    await settle();
    while (timers.any((t) => t.isActive)) {
      for (final t in [...timers]) {
        if (t.isActive) t.fire();
      }
      await settle();
    }
  }

  /// `romanize` runs asked so far.
  List<PluginRunRequest> get runs => [
    for (final call in h.runner.calls)
      if (call.script == 'romanize.lines') call,
  ];
}
