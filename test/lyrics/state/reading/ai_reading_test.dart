import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/reading/ai_reading_providers.dart';
import 'package:hilody/src/lyrics/state/reading/open_lyrics.dart';
import 'package:hilody/src/lyrics/state/reading/reading_commands.dart';
import 'package:hilody/src/lyrics/state/reading/reading_prefs_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../support/ai_reading_harness.dart';
import '../../translation/support/translation_harness.dart'
    show lyricsBoxProvider;
import '../../translation/support/translation_test_support.dart';

const _lines = ['夜空の星', 'きみの声'];

/// Two chunks at the smallest chunk size.
final _long = [for (var i = 1; i <= 12; i++) 'そら${'あ' * i}'];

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
      t.h.runner.on(plugin.installId, 'romanize', (r, _) => romanized(r));
      watch();
      t.open(id);
      await t.run();
      expect(t.runs, hasLength(1));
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
      later.listen(lyricsOpenMarkProvider(id), (_, _) {});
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
      t.h.runner.on(small.installId, 'romanize', hand.call);
      final sub = watch();
      final view = t.open(id);
      await t.run();
      expect(t.runs, hasLength(1));
      view.close();
      await t.settle();
      hand.answer(romanized);
      await t.settle();
      expect(t.runs, hasLength(1), reason: 'chunk 2 not sent');
      expect(sub.read().map.keys, _long.take(10));

      t.h.runner.on(small.installId, 'romanize', (r, _) => romanized(r));
      t.open(id);
      await t.run();
      expect(t.runs.map(sentLines), [_long.sublist(0, 10), _long.sublist(10)]);
      expect(sub.read().map.keys, _long);
    });

    test(
      'switching the source stops the unsent chunk and keeps the sent one',
      () async {
        final small = await t.install(3, maxLines: 10);
        await t.useAi(small);
        t.show(id, _long);
        final hand = HandRuns();
        t.h.runner.on(small.installId, 'romanize', hand.call);
        watch();
        t.open(id);
        await t.run();
        await t.c
            .read(readingSourceProvider.notifier)
            .set(ReadingSourceMode.auto);
        await t.settle();
        hand.answer(romanized);
        await t.settle();
        expect(t.runs, hasLength(1));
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
      t.h.runner.on(small.installId, 'romanize', hand.call);
      final sub = watch();
      t.open(id);
      await t.run();
      await t.c.read(readingAiPluginProvider.notifier).set(plugin);
      await t.settle();
      hand.answer(romanized);
      await t.run();
      expect(t.runs.where((r) => r.installId == small.installId), hasLength(1));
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
      t.h.runner.on(small.installId, 'romanize', hand.call);
      watch();
      t.open(id);
      await t.run();
      final rows = t.c.read(pluginRowsProvider);
      await rows.remove(small.installId);
      await t.install(3, maxLines: 10);
      hand.answer(romanized);
      await t.run();
      expect(t.runs, hasLength(1));
    });

    for (final midRun in [false, true]) {
      test('reinstalled and chosen again, ${midRun ? 'mid run' : 'after a '
          'failure'}: it runs without a retry', () async {
        final small = await t.install(3, maxLines: 10);
        await t.useAi(small);
        t.show(id, _long);
        final hand = HandRuns();
        t.h.runner.on(small.installId, 'romanize', hand.call);
        final sub = watch();
        t.open(id);
        await t.run();
        if (!midRun) {
          hand.answer((_) => const RunOk('not json'));
          await t.settle();
        }
        await t.c.read(pluginRowsProvider).remove(small.installId);
        final again = await t.install(3, maxLines: 10);
        t.h.runner.on(small.installId, 'romanize', (r, _) => romanized(r));
        await t.useAi(again);
        await t.run();
        if (midRun) {
          hand.answer(romanized);
          await t.run();
        }
        expect(sub.read().map.keys, _long);
        // The old install's chunk, then the new one's two: it was planned
        // while the old chunk was still in flight.
        expect(t.runs, hasLength(3));
      });
    }

    test('a failure does not try again by itself', () async {
      t.h.runner.answer(plugin.installId, 'romanize', const RunOk('not json'));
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
        t.h.runner.on(small.installId, 'romanize', hand.call);
        t.c.read(readingCommandsProvider).rerun(id);
        await t.settle();
        view.close();
        sub.close();
        await t.settle();
        hand.answer(romanized);
        await t.settle();
        hand.answer(romanized);
        await t.settle();
        expect(t.runs, hasLength(4));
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

    test('a cache cleared mid run sends no line again', () async {
      final small = await t.install(3, maxLines: 10);
      await t.useAi(small);
      t.show(id, _long);
      final hand = HandRuns();
      t.h.runner.on(small.installId, 'romanize', hand.call);
      final sub = watch();
      t.open(id);
      await t.run();
      hand.answer(romanized);
      await t.settle();
      await t.db.delete(t.db.lyricsReadings).go();
      hand.answer(romanized);
      await t.run();
      expect(t.runs, hasLength(2));
      expect(sub.read().map.keys, _long);
      final row = (await t.db.select(t.db.lyricsReadings).get()).single;
      expect(row.complete, isTrue);
      expect(row.linesJson, contains(aiText(_long.first)));
    });

    test('a cleared cache then another model only reads as differing', () async {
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
