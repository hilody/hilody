import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/data/reading/ai_reading_store.dart';
import 'package:hilody/src/lyrics/data/translation/translation_cache_store.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_failure.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/reading/ai_reading_providers.dart';
import 'package:hilody/src/lyrics/state/reading/open_lyrics.dart';
import 'package:hilody/src/lyrics/state/reading/reading_commands.dart';
import 'package:hilody/src/lyrics/state/reading/reading_prefs_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../support/async_settle.dart';
import '../../support/ai_reading_harness.dart';
import '../../translation/support/translation_harness.dart'
    show lyricsBoxProvider;
import '../../translation/support/translation_test_support.dart';

const _lines = ['夜空の星', 'きみの声'];

/// Three chunks at the smallest chunk size: two go together, one waits.
final _long = [for (var i = 1; i <= 22; i++) 'そら${'あ' * i}'];
final _chunks = [
  _long.sublist(0, 10),
  _long.sublist(10, 20),
  _long.sublist(20),
];

/// A saved read can be held back once, or made to fail.
class _HeldStore extends AiReadingStore {
  _HeldStore(super.db);

  bool broken = false;
  Completer<void>? hold;

  @override
  Future<TranslationCacheRow?> lookup(TranslationKey key) async {
    if (broken) throw StateError('read failed');
    final held = hold;
    hold = null;
    final row = await super.lookup(key);
    await held?.future;
    return row;
  }
}

/// The read that follows a counter reset works, the one after it throws.
class _FailsSecondRead extends AiReadingStore {
  _FailsSecondRead(super.db);

  int reads = -100;

  @override
  Future<TranslationCacheRow?> lookup(TranslationKey key) {
    if (++reads == 2) throw StateError('read failed');
    return super.lookup(key);
  }
}

void main() {
  late AiReadingHarness t;
  late AiPluginChoice plugin;
  late TrackId id;

  setUp(() async {
    t = AiReadingHarness();
    plugin = await t.install(1);
    await t.useAi(plugin);
    id = await t.song('a.flac', _lines);
  });
  tearDown(() => t.dispose());

  ProviderSubscription<TranslationView> watch([TrackId? track]) =>
      t.c.listen(trackAiReadingProvider(track ?? id), (_, _) {});

  /// The lyrics open with everything settled.
  Future<void> expectNoRun({TrackId? track}) async {
    watch(track);
    t.open(track ?? id);
    await t.run();
    expect(t.runs, isEmpty);
    expect(t.timers, isEmpty);
  }

  group('nothing is sent', () {
    test(
      'while better lyrics are looked for, then once they are not',
      () async {
        t.show(id, _lines, searching: true);
        await expectNoRun();
        t.show(id, _lines);
        await t.run();
        expect(t.runs, isNotEmpty);
      },
    );

    test('the song\'s source keeps it from the AI, which is said', () async {
      await t.c
          .read(appDatabaseProvider)
          .customStatement("UPDATE sources SET kind = 'webdav'");
      await expectNoRun();
      t.c.read(readingCommandsProvider)
        ..rerun(id)
        ..retry(id);
      await t.run();
      expect(t.runs, isEmpty);
      expect(
        t.c.read(trackAiReadingProvider(id)).status,
        const TranslationStatus.failed(TranslationFailure.notForAi()),
      );
    });

    for (final mode in [
      ReadingSourceMode.auto,
      ReadingSourceMode.onDeviceOnly,
    ]) {
      test('source ${mode.name}, though a plugin is chosen', () async {
        await t.c.read(readingSourceProvider.notifier).set(mode);
        await expectNoRun();
      });
    }

    test('no plugin chosen', () async {
      await t.c.read(readingAiPluginProvider.notifier).set(null);
      await expectNoRun();
    });

    test('the chosen plugin was removed', () async {
      await t.c.read(pluginRowsProvider).remove(plugin.installId);
      await expectNoRun();
    });

    test('the chosen plugin has no romanize script', () async {
      await t.useAi(await t.install(2, romanize: false));
      await expectNoRun();
    });

    test('another package took over the id, for every song', () async {
      await t.c.read(pluginRowsProvider).remove(plugin.installId);
      await t.install(1);
      await expectNoRun();
    });

    test('another package took over the id the song chose; the song does not '
        'fall back to the plugin of every song', () async {
      final other = await t.install(2);
      await t.useAi(other);
      await t.c.read(readingCommandsProvider).setTrackAiPlugin(id, plugin);
      await t.c.read(pluginRowsProvider).remove(plugin.installId);
      await t.install(1);
      await expectNoRun();
    });

    test('reading is off', () async {
      await t.c.read(readingEnabledProvider.notifier).set(false);
      await expectNoRun();
    });

    test('the style of the language is off', () async {
      await t.c.read(readingJaStyleProvider.notifier).set(JaReadingStyle.off);
      await expectNoRun();
    });

    test('a Cantonese song, though kana make it read as Japanese', () async {
      final song = await t.song('y.flac', ['明天', 'かな'], tag: 'yue');
      await expectNoRun(track: song);
    });

    test('a Cantonese song in kana only', () async {
      final song = await t.song('y.flac', ['かな'], tag: 'yue');
      await expectNoRun(track: song);
    });

    test('Latin lyrics', () async {
      final song = await t.song('l.flac', ['hello there']);
      await expectNoRun(track: song);
    });

    test('lyrics that are not open', () async {
      watch();
      await t.run();
      expect(t.runs, isEmpty);
      expect(t.timers, isEmpty);
    });
  });

  group('inputs still loading', () {
    test('the plugin list', () async {
      await t.dispose();
      t = AiReadingHarness(
        extra: [readingPluginsProvider.overrideWithValue(const AsyncLoading())],
      );
      await t.useAi(await t.install(1));
      id = await t.song('a.flac', _lines);
      await expectNoRun();
    });

    test('the choices of the song', () async {
      await t.dispose();
      final never = StreamController<TrackReadingOverride>();
      addTearDown(never.close);
      t = AiReadingHarness(
        extra: [
          trackReadingOverrideProvider.overrideWith((ref, id) => never.stream),
        ],
      );
      await t.useAi(await t.install(1));
      id = await t.song('a.flac', _lines);
      await expectNoRun();
    });
  });

  group('the send is asked for again at the last moment', () {
    void app(List<AppLifecycleState> states) => states.forEach(
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged,
    );
    const hidden = [AppLifecycleState.inactive, AppLifecycleState.hidden];
    const shown = [AppLifecycleState.inactive, AppLifecycleState.resumed];
    tearDown(() => TestWidgetsFlutterBinding.instance.resetInternalState());

    late AiPluginChoice small;
    late HandRuns hand;

    /// The first two of three chunks are in flight.
    Future<(ProviderSubscription<TranslationView>, ProviderSubscription<void>)>
    inFlight() async {
      small = await t.install(3, maxLines: 10);
      await t.useAi(small);
      t.show(id, _long);
      hand = HandRuns();
      t.h.runner.on(small.installId, 'romanize.lines', hand.call);
      final sub = watch();
      final view = t.open(id);
      await t.run();
      return (sub, view);
    }

    test('a hidden app sends no further chunk; back, only what is missing '
        'goes', () async {
      final (sub, _) = await inFlight();
      app(hidden);
      await t.settle();
      hand.answer(romanized);
      hand.answer(romanized);
      await t.run();
      expect(t.runs, hasLength(2));
      app(shown);
      await t.run();
      hand.answer(romanized);
      await t.run();
      expect(t.runs.map(sentLines), _chunks);
      expect(sub.read().map.keys, _long);
    });

    test('a waiting chunk dropped while another is in flight does not end '
        'the run of lyrics shown again', () async {
      final other = await t.song('b.flac', [for (final l in _long) 'の$l']);
      final (_, first) = await inFlight();
      first.close();
      await t.settle();
      final sub = watch(other);
      t.open(other);
      await t.run();
      // One slot free: a chunk of the new song flies, the next one waits.
      hand.answer(romanized);
      await t.settle();
      expect(t.runs, hasLength(3));
      app(hidden);
      await t.settle();
      hand.answer(romanized);
      await t.settle();
      expect(t.runs, hasLength(3), reason: 'the waiting chunk is dropped');
      app(shown);
      await t.run();
      final lines = [for (final l in _long) 'の$l'];
      hand.answer(romanized);
      await t.run();
      expect(sub.read().map.keys, lines.take(10));
      while (hand.running.isNotEmpty) {
        hand.answer(romanized);
        await t.run();
      }
      expect(t.runs.skip(2).expand(sentLines), lines);
      expect(sub.read().map.keys, lines);
    });

    test('a server error beside a dropped chunk is sent again, not lost, for '
        'lyrics shown again', () async {
      final other = await t.song('b.flac', [for (final l in _long) 'の$l']);
      final (_, first) = await inFlight();
      first.close();
      await t.settle();
      final sub = watch(other);
      t.open(other);
      await t.run();
      hand.answer(romanized);
      await t.settle();
      app(hidden);
      await t.settle();
      hand.answer(romanized);
      await t.settle();
      app(shown);
      await t.run();
      final failed = sentLines(t.runs.last);
      hand.answer((_) => const RunScriptError(RunErrorKind.server, 'x'));
      // The real wait of the reading engine before it asks again.
      await until(
        () => hand.running.isNotEmpty,
        timeout: const Duration(seconds: 10),
      );
      expect(sub.read().status, isA<StatusLoading>());
      while (hand.running.isNotEmpty) {
        hand.answer(romanized);
        await t.run();
      }
      expect(
        t.runs.skip(2).map(sentLines).where((l) => '$l' == '$failed'),
        hasLength(2),
      );
      expect(sub.read().map.keys, [for (final l in _long) 'の$l']);
    });

    test('a window without focus still counts as open', () async {
      app([AppLifecycleState.inactive]);
      watch();
      t.open(id);
      await t.run();
      expect(t.runs, hasLength(1));
    });

    test('a song that comes up while the app is hidden is not sent', () async {
      app(hidden);
      await expectNoRun();
    });

    for (final change in ['hidden', 'on another plugin', 'closed']) {
      test('the run in hand is not wanted the moment it is $change', () async {
        final (_, view) = await inFlight();
        final wanted = t.runs.first.stillWanted!;
        expect(wanted(), isTrue);
        switch (change) {
          case 'hidden':
            app(hidden);
          case 'on another plugin':
            await t.c.read(readingAiPluginProvider.notifier).set(plugin);
          default:
            view.close();
            await t.settle();
        }
        expect(wanted(), isFalse);
      });
    }

    test('a re-run that failed has no right left: a saved config asks '
        'nothing once the lyrics closed', () async {
      final sub = watch();
      final view = t.open(id);
      await t.run();
      final hand = HandRuns();
      t.h.runner.on(plugin.installId, 'romanize.lines', hand.call);
      t.c.read(readingCommandsProvider).rerun(id);
      await t.settle();
      view.close();
      await t.settle();
      hand.answer((_) => const RunOk('not json'));
      await t.settle();
      t.h.runner.on(plugin.installId, 'romanize.lines', (r, _) => romanized(r));
      await t.c
          .read(pluginConfigStoreProvider)
          .addCustomChoice(plugin.installId, 'model', 'm2');
      await t.run();
      expect(t.runs, hasLength(2));
      expect(sub.read().map.keys, _lines);
    });

    for (final change in ['set to on-device', 'tagged Cantonese']) {
      test('a re-run nobody listens to sends no further chunk once the song '
          'is $change', () async {
        final (sub, view) = await inFlight();
        hand.answer(romanized);
        hand.answer(romanized);
        await t.settle();
        hand.answer(romanized);
        await t.settle();
        t.c.read(readingCommandsProvider).rerun(id);
        await t.settle();
        view.close();
        sub.close();
        await t.settle();
        if (change == 'set to on-device') {
          await t.c
              .read(readingCommandsProvider)
              .setTrackSource(id, ReadingSourceMode.onDeviceOnly);
        } else {
          await (t.db.update(t.db.tracks)..where((x) => x.id.equals(id.value)))
              .write(const TracksCompanion(language: Value('yue')));
        }
        await t.settle();
        hand.answer(romanized);
        hand.answer(romanized);
        await t.settle();
        expect(t.runs, hasLength(5));
      });
    }

    test(
      'a retry the user asked for finishes though the lyrics close',
      () async {
        final (_, view) = await inFlight();
        hand.answer((_) => const RunOk('not json'));
        hand.answer((_) => const RunOk('not json'));
        await t.settle();
        t.c.read(trackAiReadingProvider(id).notifier).retry();
        await t.settle();
        view.close();
        await t.settle();
        hand.answer(romanized);
        hand.answer(romanized);
        await t.settle();
        hand.answer(romanized);
        await t.settle();
        expect(t.runs, hasLength(5));
      },
    );
  });

  for (final input in ['the choices of the song', 'the plugin list']) {
    test('$input loading again over old data sends nothing', () async {
      await t.dispose();
      var held = false;
      t = AiReadingHarness(
        extra: [
          if (input == 'the plugin list')
            installedPluginsProvider.overrideWith(
              (ref) => held
                  ? const Stream.empty()
                  : ref.watch(pluginRowsProvider).watchLive(),
            )
          else
            trackReadingOverrideProvider.overrideWith(
              (ref, id) => held
                  ? const Stream.empty()
                  : ref.watch(readingPrefsStoreProvider).watch(id),
            ),
        ],
      );
      await t.useAi(await t.install(1));
      id = await t.song('a.flac', _lines);
      watch();
      t.open(id);
      await t.settle();
      held = true;
      t.c.invalidate(
        input == 'the plugin list'
            ? installedPluginsProvider
            : trackReadingOverrideProvider,
      );
      await t.run();
      expect(t.runs, isEmpty);
    });
  }

  test('kana only, the language tag of the song not read yet', () async {
    await t.dispose();
    t = AiReadingHarness(
      extra: [
        lyricsFactsProvider.overrideWith((ref, id) => const Stream.empty()),
      ],
    );
    await t.useAi(await t.install(1));
    id = await t.song('k.flac', ['かな']);
    watch();
    t.open(id);
    await t.run();
    expect(t.runs, isEmpty);
    // No plan at all: nothing saved shows for a song that may be Cantonese.
    expect(t.c.read(aiReadingPlanProvider(id)), isNull);
  });

  group('a run', () {
    test(
      'open lyrics show loading at once and run after the debounce',
      () async {
        final sub = watch();
        t.open(id);
        await t.settle();
        expect(sub.read().status, const TranslationStatus.loading(0, 0));
        expect(t.runs, isEmpty);
        await t.run();
        expect(t.runs, hasLength(1));
        expect(sub.read().installId, plugin.installId);
        expect(sub.read().map.keys, _lines);
      },
    );

    test('an update in place keeps the choice', () async {
      await t.update(1);
      t.h.runner.on(plugin.installId, 'romanize.lines', (r, _) => romanized(r));
      watch();
      t.open(id);
      await t.run();
      expect(t.runs, hasLength(1));
    });

    test('an update while the lyrics are open reads as differing and asks '
        'nothing', () async {
      final sub = watch();
      t.open(id);
      await t.run();
      await t.update(1);
      await t.run();
      expect(sub.read().settingsDiffer, isTrue);
      expect(t.runs, hasLength(1));
    });

    test('closing while the saved read fails does not stay loading', () async {
      await t.dispose();
      late _FailsSecondRead store;
      t = AiReadingHarness(
        extra: [
          aiReadingStoreProvider.overrideWith(
            (ref) => store = _FailsSecondRead(ref.watch(appDatabaseProvider)),
          ),
        ],
      );
      await t.useAi(await t.install(1));
      id = await t.song('a.flac', _lines);
      final sub = watch();
      final view = t.open(id);
      await t.settle();
      store.reads = 0;
      view.close();
      await t.settle();
      expect(store.reads, 2);
      expect(sub.read().status, const TranslationStatus.idle());
    });

    test(
      'nothing but the song language goes out: brackets taken out, the '
      'chorus once, other languages and mixed lines kept back, no title',
      () async {
        final song = await t.song('m.flac', [
          '漢字(かんじ)の歌',
          'きみの声',
          'きみの声',
          '안녕하세요',
          'かな 한',
          'oh yeah',
        ]);
        watch(song);
        t.open(song);
        await t.run();
        final request = t.runs.single;
        expect(sentLines(request), ['漢字の歌', 'きみの声']);
        expect('${request.input}', isNot(contains('Song')));
        expect('${request.input}', isNot(contains('Artist')));
      },
    );

    test('another app run over the same database asks nothing', () async {
      watch();
      t.open(id);
      await t.run();
      final later = t.h.newContainer();
      addTearDown(later.dispose);
      later.read(lyricsBoxProvider.notifier).show(id, _lines);
      final sub = later.listen(trackAiReadingProvider(id), (_, _) {});
      later.listen(lyricsOpenMarkProvider((id, null)), (_, _) {});
      await t.run();
      expect(sub.read().map.keys, _lines);
      expect(t.runs, hasLength(1));
    });

    test('a damaged row is read again', () async {
      watch();
      final view = t.open(id);
      await t.run();
      view.close();
      await t.settle();
      await t.db.customStatement("UPDATE lyrics_readings SET lines_json = '['");
      t.open(id);
      await t.run();
      expect(t.runs, hasLength(2));
    });

    test('a half saved row sends only the missing lines; closing stops the '
        'unsent chunk', () async {
      final small = await t.install(3, maxLines: 10);
      await t.useAi(small);
      t.show(id, _long);
      final hand = HandRuns();
      t.h.runner.on(small.installId, 'romanize.lines', hand.call);
      final sub = watch();
      final view = t.open(id);
      await t.run();
      expect(t.runs, hasLength(2));
      view.close();
      await t.settle();
      hand.answer(romanized);
      hand.answer(romanized);
      await t.settle();
      expect(t.runs, hasLength(2), reason: 'chunk 3 not sent');
      expect(sub.read().map.keys, _long.take(20));

      t.h.runner.on(small.installId, 'romanize.lines', (r, _) => romanized(r));
      t.open(id);
      await t.run();
      expect(t.runs.map(sentLines), _chunks);
      expect(sub.read().map.keys, _long);
    });

    test(
      'switching the source stops the unsent chunk and keeps the sent one',
      () async {
        final small = await t.install(3, maxLines: 10);
        await t.useAi(small);
        t.show(id, _long);
        final hand = HandRuns();
        t.h.runner.on(small.installId, 'romanize.lines', hand.call);
        watch();
        t.open(id);
        await t.run();
        await t.c
            .read(readingSourceProvider.notifier)
            .set(ReadingSourceMode.auto);
        await t.settle();
        hand.answer(romanized);
        hand.answer(romanized);
        await t.settle();
        expect(t.runs, hasLength(2));
        final row = (await t.db.select(t.db.lyricsReadings).get()).single;
        expect((row.source, row.complete), (small.installId, false));
      },
    );

    test('choosing another plugin mid run stops the old one and keeps what it '
        'was sent under its own id', () async {
      final small = await t.install(3, maxLines: 10);
      await t.useAi(small);
      t.show(id, _long);
      final hand = HandRuns();
      t.h.runner.on(small.installId, 'romanize.lines', hand.call);
      final sub = watch();
      t.open(id);
      await t.run();
      await t.c.read(readingAiPluginProvider.notifier).set(plugin);
      await t.settle();
      hand.answer(romanized);
      hand.answer(romanized);
      await t.run();
      expect(t.runs.where((r) => r.installId == small.installId), hasLength(2));
      expect(sub.read().installId, plugin.installId);
      final saved = await t.db.select(t.db.lyricsReadings).get();
      expect(saved.map((r) => r.source).toSet(), {
        small.installId,
        plugin.installId,
      });
    });

    test('a reinstall between two chunks sends nothing more', () async {
      final small = await t.install(3, maxLines: 10);
      await t.useAi(small);
      t.show(id, _long);
      final hand = HandRuns();
      t.h.runner.on(small.installId, 'romanize.lines', hand.call);
      watch();
      t.open(id);
      await t.run();
      final rows = t.c.read(pluginRowsProvider);
      await rows.remove(small.installId);
      await t.install(3, maxLines: 10);
      hand.answer(romanized);
      hand.answer(romanized);
      await t.run();
      expect(t.runs, hasLength(2));
    });

    for (final midRun in [false, true]) {
      test(
        'reinstalled and chosen again, ${midRun ? 'mid run' : 'after a '
                  'failure'}: it runs without a retry',
        () async {
          final small = await t.install(3, maxLines: 10);
          await t.useAi(small);
          t.show(id, _long);
          final hand = HandRuns();
          t.h.runner.on(small.installId, 'romanize.lines', hand.call);
          final sub = watch();
          t.open(id);
          await t.run();
          if (!midRun) {
            hand.answer((_) => const RunOk('not json'));
            hand.answer((_) => const RunOk('not json'));
            await t.settle();
          }
          await t.c.read(pluginRowsProvider).remove(small.installId);
          final again = await t.install(3, maxLines: 10);
          t.h.runner.on(
            small.installId,
            'romanize.lines',
            (r, _) => romanized(r),
          );
          await t.useAi(again);
          await t.run();
          if (midRun) {
            hand.answer(romanized);
            hand.answer(romanized);
            await t.run();
          }
          expect(sub.read().map.keys, _long);
          // The old install's two chunks, then the new one's three.
          expect(t.runs, hasLength(5));
        },
      );
    }

    test('a failure does not try again by itself', () async {
      t.h.runner.answer(
        plugin.installId,
        'romanize.lines',
        const RunOk('not json'),
      );
      watch();
      final view = t.open(id);
      await t.run();
      final asked = t.runs.length;
      view.close();
      await t.settle();
      t.open(id);
      await t.run();
      expect(t.runs, hasLength(asked));
    });

    test(
      'a re-run the user asked for finishes though the lyrics close',
      () async {
        final small = await t.install(3, maxLines: 10);
        await t.useAi(small);
        t.show(id, _long);
        final sub = watch();
        final view = t.open(id);
        await t.run();
        final hand = HandRuns();
        t.h.runner.on(small.installId, 'romanize.lines', hand.call);
        t.c.read(readingCommandsProvider).rerun(id);
        await t.settle();
        view.close();
        sub.close();
        await t.settle();
        hand.answer(romanized);
        hand.answer(romanized);
        await t.settle();
        hand.answer(romanized);
        await t.settle();
        expect(t.runs, hasLength(6));
      },
    );

    test(
      'a re-run keeps the old time until the new reading is saved',
      () async {
        final sub = watch();
        t.open(id);
        await t.run();
        final first = sub.read().madeAt;
        expect(first, t.h.clock.millisecondsSinceEpoch);
        final hand = HandRuns();
        t.h.runner.on(plugin.installId, 'romanize.lines', hand.call);
        t.h.clock = t.h.clock.add(const Duration(minutes: 1));
        t.c.read(readingCommandsProvider).rerun(id);
        await t.settle();
        expect(sub.read().madeAt, first);
        hand.answer(romanized);
        await t.settle();
        expect(sub.read().status, const TranslationStatus.ready());
        expect(sub.read().madeAt, t.h.clock.millisecondsSinceEpoch);
      },
    );

    test('another model reads as differing and runs nothing; another style or '
        'note does not', () async {
      final sub = watch();
      t.open(id);
      await t.run();
      final config = t.c.read(pluginConfigStoreProvider);
      await config.addCustomChoice(plugin.installId, 'style', 'formal');
      await config.setValue(plugin.installId, 'customInstruction', 'x');
      await t.run();
      expect(sub.read().settingsDiffer, isFalse);
      await config.addCustomChoice(plugin.installId, 'model', 'm2');
      await t.run();
      expect(sub.read().settingsDiffer, isTrue);
      expect(t.runs, hasLength(1));
    });

    test('two chunks go together and the second back shows at once', () async {
      final small = await t.install(3, maxLines: 10);
      await t.useAi(small);
      t.show(id, _long);
      final hand = HandRuns();
      t.h.runner.on(small.installId, 'romanize.lines', hand.call);
      final sub = watch();
      t.open(id);
      await t.run();
      expect(t.runs.map(sentLines), _chunks.take(2));
      hand.answer(romanized, at: 1);
      await t.settle();
      expect(sub.read().status, const TranslationStatus.loading(1, 3));
      expect(sub.read().map.keys.toSet(), _chunks[1].toSet());
      expect(t.runs, hasLength(2), reason: 'the third waits for the round');
      hand.answer(romanized);
      await t.settle();
      hand.answer(romanized);
      await t.settle();
      expect(sub.read().status, const TranslationStatus.ready());
      for (final line in _long) {
        expect(sub.read().map[line], contains('"${aiText(line)}"'));
      }
    });

    test('one chunk fails, one is kept; a retry sends only the rest', () async {
      final small = await t.install(3, maxLines: 10);
      await t.useAi(small);
      t.show(id, _long);
      final hand = HandRuns();
      t.h.runner.on(small.installId, 'romanize.lines', hand.call);
      final sub = watch();
      t.open(id);
      await t.run();
      hand.answer((_) => const RunOk('not json'));
      await t.settle();
      hand.answer(romanized);
      await t.settle();
      expect(sub.read().status, isA<StatusFailed>());
      expect(sub.read().map.keys, _chunks[1]);
      expect(t.runs, hasLength(2));
      t.h.runner.on(small.installId, 'romanize.lines', (r, _) => romanized(r));
      t.c.read(trackAiReadingProvider(id).notifier).retry();
      await t.run();
      expect(t.runs.skip(2).expand(sentLines), [..._chunks[0], ..._chunks[2]]);
      expect(sub.read().map.keys.toSet(), _long.toSet());
    });

    test('lines on screen never drop out while a run fails, is retried and '
        'is opened again', () async {
      final small = await t.install(3, maxLines: 10);
      await t.useAi(small);
      t.show(id, _long);
      final hand = HandRuns();
      t.h.runner.on(small.installId, 'romanize.lines', hand.call);
      final counts = <int>[];
      t.c.listen(
        trackAiReadingProvider(id),
        (_, next) => counts.add(next.map.length),
      );
      final view = t.open(id);
      await t.run();
      hand.answer(romanized);
      await t.settle();
      hand.answer((_) => const RunOk('not json'));
      await t.settle();
      t.c.read(trackAiReadingProvider(id).notifier).retry();
      await t.run();
      view.close();
      await t.settle();
      hand.answer(romanized);
      await t.settle();
      t.open(id);
      await t.run();
      while (hand.running.isNotEmpty) {
        hand.answer(romanized);
        await t.run();
      }
      expect(counts, orderedEquals([...counts]..sort()));
      expect(counts.last, _long.length);
    });

    test('a failed read of the saved lines still shows the new status, and a '
        'late read does not bring an old one back', () async {
      for (final broken in [true, false]) {
        await t.dispose();
        late _HeldStore store;
        t = AiReadingHarness(
          extra: [
            aiReadingStoreProvider.overrideWith(
              (ref) => store = _HeldStore(ref.watch(appDatabaseProvider)),
            ),
          ],
        );
        final small = await t.install(3, maxLines: 10);
        await t.useAi(small);
        id = await t.song('a.flac', _long);
        final hand = HandRuns();
        t.h.runner.on(small.installId, 'romanize.lines', hand.call);
        final sub = watch();
        t.open(id);
        await t.run();
        final held = Completer<void>();
        if (broken) {
          store.broken = true;
          hand.answer((_) => const RunOk('not json'));
        } else {
          store.hold = held;
          hand.answer(romanized);
        }
        await t.settle();
        hand.answer((_) => const RunOk('not json'));
        await t.settle();
        held.complete();
        await t.settle();
        expect(sub.read().status, isA<StatusFailed>(), reason: '$broken');
      }
    });

    test('a cache cleared mid run sends no line again', () async {
      final small = await t.install(3, maxLines: 10);
      await t.useAi(small);
      t.show(id, _long);
      final hand = HandRuns();
      t.h.runner.on(small.installId, 'romanize.lines', hand.call);
      final sub = watch();
      t.open(id);
      await t.run();
      hand.answer(romanized, at: 1);
      await t.settle();
      await t.db.delete(t.db.lyricsReadings).go();
      hand.answer(romanized);
      await t.settle();
      hand.answer(romanized);
      await t.run();
      expect(t.runs, hasLength(3));
      expect(sub.read().map.keys.toSet(), _long.toSet());
      final row = (await t.db.select(t.db.lyricsReadings).get()).single;
      expect(row.complete, isTrue);
      expect(row.linesJson, contains(aiText(_long.first)));
    });

    for (final before in ['in this run', 'by an earlier run']) {
      test('lines read with the old model $before stay marked as such after '
          'the cache is cleared mid run', () async {
        final small = await t.install(3, maxLines: 10);
        await t.useAi(small);
        t.show(id, _long);
        final hand = HandRuns();
        t.h.runner.on(small.installId, 'romanize.lines', hand.call);
        final sub = watch();
        final view = t.open(id);
        await t.run();
        if (before == 'by an earlier run') {
          view.close();
          await t.settle();
          hand.answer(romanized);
          hand.answer(romanized);
          await t.settle();
        }
        await t.c
            .read(pluginConfigStoreProvider)
            .addCustomChoice(small.installId, 'model', 'm2');
        await t.settle();
        if (before == 'by an earlier run') {
          t.open(id);
          await t.run();
        } else {
          hand.answer(romanized);
          hand.answer(romanized);
          await t.settle();
        }
        await t.db.delete(t.db.lyricsReadings).go();
        hand.answer(romanized);
        await t.run();
        expect(t.runs, hasLength(3));
        expect(sub.read().map.keys, _long);
        expect(sub.read().settingsDiffer, isTrue);
      });
    }

    test(
      'a cleared cache then another model only reads as differing',
      () async {
        final sub = watch();
        t.open(id);
        await t.run();
        await t.db.delete(t.db.lyricsReadings).go();
        await t.c
            .read(pluginConfigStoreProvider)
            .addCustomChoice(plugin.installId, 'model', 'm2');
        await t.run();
        expect(t.runs, hasLength(1));
        expect(sub.read().settingsDiffer, isTrue);
        expect(sub.read().map.keys, _lines);
      },
    );

    test('a re-run after the cache was cleared and the model changed keeps '
        'the reading on screen', () async {
      final sub = watch();
      t.open(id);
      await t.run();
      await t.db.delete(t.db.lyricsReadings).go();
      await t.c
          .read(pluginConfigStoreProvider)
          .addCustomChoice(plugin.installId, 'model', 'm2');
      await t.run();
      t.h.runner.on(plugin.installId, 'romanize.lines', HandRuns().call);
      t.c.read(readingCommandsProvider).rerun(id);
      await t.settle();
      expect(sub.read().status, isA<StatusLoading>());
      expect(sub.read().map.keys, _lines);
    });

    test('a cleared cache then a new style or size asks nothing', () async {
      watch();
      t.open(id);
      await t.run();
      await t.db.delete(t.db.lyricsReadings).go();
      await t.c
          .read(readingJaStyleProvider.notifier)
          .set(JaReadingStyle.romajiOnly);
      await t.c.read(readingSizeProvider.notifier).set(ReadingSize.large);
      await t.run();
      expect(t.runs, hasLength(1));
    });
  });
}
