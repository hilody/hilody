import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody/src/text/state/text_providers.dart';

import '../../../plugins/data/store_test_support.dart';
import '../../../text/data/fake_dict_catalog.dart';
import '../../support/ai_reading_harness.dart';
import '../../translation/support/translation_harness.dart'
    show lyricsBoxProvider;
import '../../translation/support/translation_test_support.dart';

/// Reads every text as `engine`, with ruby over its first character.
class _Engine implements Romanizer {
  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async => ReadingBatch(
    lines: {
      for (final t in texts)
        t: const LineReading(
          text: 'engine',
          ruby: [RubySpan(start: 0, end: 1, text: 'え')],
        ),
    },
    usedDictionary: true,
  );
}

const _lines = ['夜空の星', '声(こえ)の歌'];

void main() {
  late AiReadingHarness t;
  late AiPluginChoice plugin;
  late TrackId id;

  setUp(() async {
    t = AiReadingHarness(
      extra: [romanizerProvider.overrideWithValue(_Engine())],
    );
    plugin = await t.install(1);
    await t.useAi(plugin);
    id = await t.song('a.flac', _lines);
  });
  tearDown(() => t.dispose());

  LyricsReadingKey keyOf() => (
    trackId: id,
    lyrics: (t.c.read(lyricsBoxProvider)[id]! as LyricsShown).lyrics,
  );

  ProviderSubscription<AsyncValue<LyricsReading?>> watch() =>
      t.c.listen(lyricsReadingProvider(keyOf()), (_, _) {});

  test('watching the reading asks nothing until the lyrics open', () async {
    final sub = watch();
    await t.run();
    expect(t.runs, isEmpty);
    expect(sub.read().value!.readingForText(_lines.first)!.text, 'engine');
  });

  test('the AI reading replaces the engine one, brackets in the words win '
      'over it, and the plugin is credited', () async {
    t.h.runner.on(
      plugin.installId,
      'romanize.lines',
      (r, _) => RunOk(
        jsonEncode([
          for (final line in sentLines(r))
            {
              'text': 'ai reading',
              if (line == '声の歌')
                'segments': [
                  {'text': '声', 'ruby': 'せい'},
                  {'text': 'の'},
                  {'text': '歌', 'ruby': 'うた'},
                ],
            },
        ]),
      ),
    );
    final sub = watch();
    final view = t.open(id);
    await t.run();
    final reading = sub.read().value!;
    expect(sentLines(t.runs.single), ['夜空の星', '声の歌']);
    final plain = reading.readingForText(_lines[0])!;
    expect(plain.text, 'ai reading');
    final bracketed = reading.readingForText(_lines[1])!;
    expect(bracketed.displayText, '声の歌');
    expect(bracketed.ruby.map((r) => r.text), ['こえ']);
    expect(bracketed.text, 'ai reading');
    final source = reading.source as CombinedReadingSource;
    expect(source.plugin.installId, plugin.installId);
    expect(source.plugin.pluginName, 'Plugin 1');

    // Closing keeps what is shown and asks nothing more.
    view.close();
    await t.run();
    expect(sub.read().value!.readingForText(_lines[0])!.text, 'ai reading');
    expect(t.runs, hasLength(1));
  });

  test('a line the AI could not read comes from the engine', () async {
    t.h.runner.on(
      plugin.installId,
      'romanize.lines',
      (r, _) => romanized(r, unusable: {'声の歌'}),
    );
    final sub = watch();
    t.open(id);
    await t.run();
    final reading = sub.read().value!;
    expect(reading.readingForText(_lines[0])!.text, aiText(_lines[0]));
    expect(reading.readingForText(_lines[1])!.text, 'engine');
    expect(reading.source, isA<CombinedReadingSource>());
  });

  test('back on Automatic the AI reading is not used', () async {
    final sub = watch();
    t.open(id);
    await t.run();
    await t.c.read(readingSourceProvider.notifier).set(ReadingSourceMode.auto);
    await t.run();
    expect(sub.read().value!.readingForText(_lines[0])!.text, 'engine');
    expect(t.runs, hasLength(1));
  });

  test('a cleared cache keeps the open reading on screen', () async {
    final sub = watch();
    t.open(id);
    await t.run();
    await t.c.read(readingCacheProvider).clear();
    await t.run();
    expect(
      sub.read().value!.readingForText(_lines[0])!.text,
      aiText(_lines[0]),
    );
    expect(t.runs, hasLength(1));
  });

  test('the AI source never uses a reading that came with the words', () async {
    final shown = keyOf().lyrics;
    final online = Lyrics(
      lines: shown.lines,
      synced: shown.synced,
      origin: LyricsOrigin.online,
      online: OnlineLyricsRef(
        providerId: 'p',
        providerName: 'Plugin',
        remoteId: 'r',
        how: OnlineHow.values.first,
        reading: LyricsReading(
          source: const PluginReadingSource(installId: 'p'),
          language: 'ja',
          byText: {_lines.first: const LineReading(text: 'sent')},
        ),
      ),
    );
    final sub = t.c.listen(
      lyricsReadingProvider((trackId: id, lyrics: online)),
      (_, _) {},
    );
    await t.run();
    expect(sub.read().value!.readingForText(_lines.first)!.text, 'engine');
  });

  test('the dictionary notice waits while the AI reads', () async {
    await t.dispose();
    t = AiReadingHarness(
      dictionaries: true,
      extra: [
        romanizerProvider.overrideWithValue(_Engine()),
        dictCatalogProvider.overrideWithValue(FakeDictCatalog({})),
      ],
    );
    await t.useAi(await t.install(1));
    id = await t.song('a.flac', _lines);
    final hand = HandRuns();
    t.h.runner.on(testInstallId(1), 'romanize.lines', hand.call);
    final sub = t.c.listen(lyricsDictPromptProvider(keyOf()), (_, _) {});
    await t.settle();
    expect(sub.read(), ReadingLang.ja, reason: 'Han the engine left');
    t.open(id);
    await t.run();
    expect(sub.read(), isNull);
  });
}
