import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/lyrics/data/reading/reading_cache.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/online_resolution.dart';
import 'package:hilody/src/lyrics/domain/online/online_rows.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_prefs_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/domain/reading_segment.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody/src/text/state/text_providers.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';
import '../../../text/data/fake_dict_catalog.dart';

class _StubRomanizer implements Romanizer {
  _StubRomanizer(this.map);

  final Map<String, LineReading> map;
  int calls = 0;

  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async {
    calls++;
    return ReadingBatch(
      lines: {
        for (final t in texts)
          if (map.containsKey(t)) t: map[t]!,
      },
      usedDictionary: true,
    );
  }
}

/// Reads nothing, noting the languages it was asked for.
class _LangRomanizer implements Romanizer {
  final asked = <ReadingLang>[];

  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async {
    asked.add(lang);
    return ReadingBatch.empty;
  }
}

/// A catalog whose Japanese dictionary a test installs and removes.
class _Catalog extends FakeDictCatalog {
  _Catalog() : super({});

  final _changes = StreamController<DictStatus>.broadcast();

  @override
  Stream<DictStatus> watch(ReadingLang lang) async* {
    yield statusOf(lang);
    yield* _changes.stream;
  }

  void setJa(DictStatus status) {
    statuses[ReadingLang.ja] = status;
    _changes.add(status);
  }
}

/// Like the Rust engine: without [catalog]'s dictionary only kana are read and
/// kanji are copied through.
class _DictRomanizer implements Romanizer {
  _DictRomanizer(this.catalog);

  final _Catalog catalog;

  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async {
    final installed = catalog.statusOf(ReadingLang.ja) is DictDownloaded;
    return ReadingBatch(
      lines: {
        for (final t in texts)
          t: LineReading(
            text: t == 'さよなら'
                ? 'sayonara'
                : installed
                ? 'yozora no hoshi'
                : '夜空no星',
          ),
      },
      usedDictionary: installed,
    );
  }
}

/// Reads `read`, after [gate] when set; notes the token of every call.
class _HeldRomanizer implements Romanizer {
  Completer<void>? gate;
  Object? error;
  final tokens = <CancelToken?>[];

  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async {
    tokens.add(cancel);
    if (error case final e?) throw e;
    await gate?.future;
    return ReadingBatch(
      lines: {for (final t in texts) t: const LineReading(text: 'read')},
      usedDictionary: false,
    );
  }
}

Lyrics _lyricsOf(List<String> lines) => Lyrics(
  lines: [
    for (var i = 0; i < lines.length; i++)
      LyricLine(Duration(seconds: i * 4), lines[i]),
  ],
  synced: true,
  origin: LyricsOrigin.lrc,
);

Future<LyricsReading?> _readEventually(
  ProviderContainer container,
  LyricsReadingKey key,
) async {
  final sub = container.listen(lyricsReadingProvider(key), (_, _) {});
  addTearDown(sub.close);
  for (var i = 0; i < 10; i++) {
    final v = sub.read();
    if (v is AsyncData<LyricsReading?>) return v.value;
    await pumpEventQueue();
  }
  return sub.read().asData?.value;
}

void main() {
  test(
    'failed online update rolls back all readings without notifying',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      await db.customStatement('''
      INSERT INTO lyrics_readings (content_hash, source, language, lines_json, updated_at)
      VALUES ('a','engine','ja','[]',1), ('b','engine','zh','[]',1)
    ''');
      await db.customStatement('''
      INSERT INTO online_lyrics (cache_key, provider_id, status, remote_id, plain_text, romanized_text, fetched_at)
      VALUES ('k','p','found','r','夜','yoru',1)
    ''');
      await db.customStatement('''
      CREATE TRIGGER fail_update BEFORE UPDATE ON online_lyrics
      BEGIN SELECT RAISE(ABORT, 'update blocked'); END
    ''');
      var notified = false;
      final cache = ReadingCache(db, onCleared: () => notified = true);
      await expectLater(
        cache.clear(),
        throwsA(
          predicate<Object>((e) => e.toString().contains('update blocked')),
        ),
      );
      expect(await db.select(db.lyricsReadings).get(), hasLength(2));
      expect(notified, isFalse);
    },
  );

  test(
    'clearing readings refreshes open lyrics and preserves pinned readings',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      final track = await addTrack(
        db,
        await addSource(db),
        locator: 'song.flac',
      );
      await db.customStatement(
        "INSERT INTO lyrics_readings (content_hash, source, language, lines_json, updated_at) VALUES ('h','engine','ja','夜',1)",
      );
      await db.customStatement(
        "INSERT INTO online_lyrics (cache_key, provider_id, status, remote_id, plain_text, romanized_text, romanized_language, ruby_json, fetched_at) VALUES ('k','p','found','r','夜','yoru','ja','{}',1)",
      );
      await db.customStatement(
        "INSERT INTO lyrics_pins (track_id, uid, provider_id, provider_name, remote_id, plain_text, romanized_text, romanized_language, ruby_json, pinned_at, updated_at) VALUES (?, 'u','p','P','r','夜','yoru','ja','{}',1,1)",
        [track],
      );
      final pin = await db.select(db.lyricsPins).getSingle();
      final romanizer = _StubRomanizer({'よる': const LineReading(text: 'yoru')});
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          romanizerProvider.overrideWithValue(romanizer),
        ],
      );
      addTearDown(container.dispose);
      final key = (trackId: null, lyrics: _lyricsOf(['よる']));
      expect(await _readEventually(container, key), isNotNull);
      expect(romanizer.calls, 1);
      final cache = container.read(readingCacheProvider);
      expect(await cache.sizeBytes(), 3 + 4 + 2 + 2);
      await cache.clear();
      await container.pump();
      expect(await _readEventually(container, key), isNotNull);
      expect(romanizer.calls, 2);
      expect(await cache.sizeBytes(), 0);
      expect(await db.select(db.lyricsReadings).get(), isEmpty);
      final online = await db.select(db.onlineLyrics).getSingle();
      expect(online.plainText, '夜');
      expect(online.romanizedText, isNull);
      expect(online.romanizedLanguage, isNull);
      expect(online.rubyJson, isNull);
      expect(await db.select(db.lyricsPins).getSingle(), pin);
    },
  );

  group('lyricsReadingProvider', () {
    test('returns null for non-CJK lyrics without calling romanizer', () async {
      final romanizer = _StubRomanizer(const {});
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          romanizerProvider.overrideWithValue(romanizer),
        ],
      );
      addTearDown(container.dispose);

      final lyrics = _lyricsOf(['Hello world', 'Good night']);
      final result = await _readEventually(container, (
        trackId: null,
        lyrics: lyrics,
      ));
      expect(result, isNull);
      expect(romanizer.calls, 0);
    });

    test(
      'extracts inline bracketed readings and merges romanizer text',
      () async {
        const line = '夜空（よぞら）に光る';
        final romanizer = _StubRomanizer({
          '夜空に光る': const LineReading(text: 'yozora ni hikaru'),
        });
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            romanizerProvider.overrideWithValue(romanizer),
            trackReadingOverrideProvider.overrideWith(
              (ref, id) => Stream.value(TrackReadingOverride.empty),
            ),
          ],
        );
        addTearDown(container.dispose);

        final lyrics = _lyricsOf([line]);
        final reading = await _readEventually(container, (
          trackId: const TrackId(1),
          lyrics: lyrics,
        ));

        expect(reading, isNotNull);
        expect(reading!.language, 'ja');
        final lr = reading.readingForText(line);
        expect(lr, isNotNull);
        expect(lr!.displayText, '夜空に光る');
        expect(lr.ruby, const [RubySpan(start: 0, end: 2, text: 'よぞら')]);
        expect(lr.text, 'yozora ni hikaru');
      },
    );

    test('drops the segments of a stripped text when ruby is off', () async {
      const line = '夜空（よぞら）に';
      final romanizer = _StubRomanizer({
        '夜空に': const LineReading(
          text: 'yozora ni',
          ruby: [RubySpan(start: 0, end: 2, text: 'よぞら')],
          segments: [
            ReadingSegment(srcStart: 2, srcEnd: 3, readStart: 7, readEnd: 9),
          ],
        ),
      });
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          romanizerProvider.overrideWithValue(romanizer),
          trackReadingOverrideProvider.overrideWith(
            (ref, id) => Stream.value(TrackReadingOverride.empty),
          ),
        ],
      );
      addTearDown(container.dispose);
      final key = (trackId: const TrackId(1), lyrics: _lyricsOf([line]));
      final both = await _readEventually(container, key);
      expect(both!.readingForText(line)!.segments, hasLength(1));
      await container
          .read(readingJaStyleProvider.notifier)
          .set(JaReadingStyle.romajiOnly);
      final romaji = container.read(lyricsReadingProvider(key)).asData?.value;
      expect(romaji!.readingForText(line)!.text, 'yozora ni');
      expect(romaji.readingForText(line)!.segments, isEmpty);
    });

    test('applies global toggle and per-language styles without re-running romanizer', () async {
      const jaLine = '夜空に光る星';
      final romanizer = _StubRomanizer({
        jaLine: const LineReading(
          ruby: [
            RubySpan(start: 0, end: 2, text: 'よぞら'),
            RubySpan(start: 3, end: 4, text: 'ひか'),
            RubySpan(start: 5, end: 6, text: 'ほし'),
          ],
          text: 'yozora ni hikaru hoshi',
        ),
      });
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          romanizerProvider.overrideWithValue(romanizer),
        ],
      );
      addTearDown(container.dispose);

      final key = (trackId: null, lyrics: _lyricsOf([jaLine]));
      final both = await _readEventually(container, key);
      expect(both!.readingForText(jaLine)!.hasRuby, isTrue);
      expect(both.readingForText(jaLine)!.hasText, isTrue);
      expect(romanizer.calls, 1);

      // Furigana only drops the romanized line while keeping ruby.
      await container
          .read(readingJaStyleProvider.notifier)
          .set(JaReadingStyle.furiganaOnly);
      final furiOnly = container.read(lyricsReadingProvider(key)).asData?.value;
      expect(furiOnly!.readingForText(jaLine)!.hasRuby, isTrue);
      expect(furiOnly.readingForText(jaLine)!.hasText, isFalse);
      expect(romanizer.calls, 1);

      // Romaji only drops ruby while keeping the romanized line.
      await container
          .read(readingJaStyleProvider.notifier)
          .set(JaReadingStyle.romajiOnly);
      final romajiOnly = container
          .read(lyricsReadingProvider(key))
          .asData
          ?.value;
      expect(romajiOnly!.readingForText(jaLine)!.hasRuby, isFalse);
      expect(romajiOnly.readingForText(jaLine)!.text, 'yozora ni hikaru hoshi');
      expect(romanizer.calls, 1);

      // Global off returns null.
      await container.read(readingEnabledProvider.notifier).set(false);
      expect(container.read(lyricsReadingProvider(key)).asData?.value, isNull);
    });

    test(
      'applies per-language styles independently for ja, zh, and ko',
      () async {
        const zhLine = '月亮照亮小路';
        const koLine = '별이 빛나는 밤';
        final romanizer = _StubRomanizer({
          zhLine: const LineReading(
            ruby: [RubySpan(start: 0, end: 1, text: 'yuè')],
            text: 'yuèliang zhàoliàng xiǎo lù',
          ),
          koLine: const LineReading(text: 'byeori binnaneun bam'),
        });
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            romanizerProvider.overrideWithValue(romanizer),
          ],
        );
        addTearDown(container.dispose);

        // Default zh style is pinyinUnder (no ruby, text only).
        final zhKey = (trackId: null, lyrics: _lyricsOf([zhLine]));
        final zhDefault = await _readEventually(container, zhKey);
        expect(zhDefault!.readingForText(zhLine)!.hasRuby, isFalse);
        expect(zhDefault.readingForText(zhLine)!.hasText, isTrue);

        // Switch zh to pinyinAbove (ruby only, no line).
        await container
            .read(readingZhStyleProvider.notifier)
            .set(ZhReadingStyle.pinyinAbove);
        final zhAbove = container
            .read(lyricsReadingProvider(zhKey))
            .asData
            ?.value;
        expect(zhAbove!.readingForText(zhLine)!.hasRuby, isTrue);
        expect(zhAbove.readingForText(zhLine)!.hasText, isFalse);

        // Korean stays active independently of zh style.
        final koKey = (trackId: null, lyrics: _lyricsOf([koLine]));
        final koReading = await _readEventually(container, koKey);
        expect(koReading!.readingForText(koLine)!.text, 'byeori binnaneun bam');

        // Disabling Korean does not affect Chinese.
        await container
            .read(readingKoStyleProvider.notifier)
            .set(KoReadingStyle.off);
        expect(
          container.read(lyricsReadingProvider(koKey)).asData?.value,
          isNull,
        );
        expect(
          container.read(lyricsReadingProvider(zhKey)).asData?.value,
          isNotNull,
        );
      },
    );

    test(
      'playingLyricsReadingProvider follows playingLyricsProvider',
      () async {
        const jaLine = '夜空（よぞら）に光る';
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            trackReadingOverrideProvider.overrideWith(
              (ref, id) => Stream.value(TrackReadingOverride.empty),
            ),
            playingLyricsProvider.overrideWithValue(
              PlayingLyrics(
                entryId: 1,
                trackId: const TrackId(7),
                lyrics: LyricsShown(_lyricsOf([jaLine])),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(playingLyricsReadingProvider, (_, _) {});
        addTearDown(sub.close);
        for (var i = 0; i < 10; i++) {
          if (sub.read() is AsyncData<LyricsReading?>) break;
          await pumpEventQueue();
        }
        final reading = sub.read().asData?.value;
        expect(reading, isNotNull);
        expect(reading!.source, const InlineReadingSource());
        expect(reading.readingForText(jaLine)!.displayText, '夜空に光る');
      },
    );
  });

  test('an open song recomputes when its dictionary changes', () async {
    const line = '夜空の星';
    final catalog = _Catalog();
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        dictCatalogProvider.overrideWithValue(catalog),
        romanizerProvider.overrideWithValue(_DictRomanizer(catalog)),
      ],
    );
    addTearDown(container.dispose);
    final key = (trackId: null, lyrics: _lyricsOf([line, 'さよなら']));
    final sub = container.listen(lyricsReadingProvider(key), (_, _) {});
    addTearDown(sub.close);
    String? shown() => sub.read().asData?.value?.readingForText(line)?.text;
    String? kana() => sub.read().asData?.value?.readingForText('さよなら')?.text;

    await pumpEventQueue();
    expect(shown(), isNull);
    expect(kana(), 'sayonara');
    catalog.setJa(const DictDownloaded(sizeBytes: 1, version: 'aaaaaaaa'));
    await pumpEventQueue();
    expect(shown(), 'yozora no hoshi');
    catalog.setJa(const DictNotDownloaded());
    await pumpEventQueue();
    expect(shown(), isNull);
    expect(kana(), 'sayonara');
  });

  test('romaji only asks for the dictionary while kanji are unread', () async {
    final catalog = _Catalog();
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        dictionariesPublishedProvider.overrideWithValue(true),
        dictCatalogProvider.overrideWithValue(catalog),
        romanizerProvider.overrideWithValue(_DictRomanizer(catalog)),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(readingJaStyleProvider.notifier)
        .set(JaReadingStyle.romajiOnly);
    final key = (trackId: null, lyrics: _lyricsOf(['夜空の星']));
    final sub = container.listen(lyricsDictPromptProvider(key), (_, _) {});
    addTearDown(sub.close);
    await pumpEventQueue();
    expect(sub.read(), ReadingLang.ja);
  });

  test(
    'the next opening uses the stored reading until it is cleared',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      const line = '별이 빛나는 밤';
      final romanizer = _StubRomanizer({
        line: const LineReading(text: 'byeori binnaneun bam'),
      });
      ProviderContainer open() {
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            appDatabaseProvider.overrideWithValue(db),
            textEngineVersionProvider.overrideWithValue('9'),
            romanizerProvider.overrideWithValue(romanizer),
          ],
        );
        addTearDown(container.dispose);
        return container;
      }

      final key = (trackId: null, lyrics: _lyricsOf([line]));
      final first = await _readEventually(open(), key);
      final container = open();
      final again = await _readEventually(container, key);
      expect(romanizer.calls, 1);
      expect(again, first);
      expect(again!.source, const EngineReadingSource(engineVersion: '9'));

      await container.read(readingCacheProvider).clear();
      await pumpEventQueue();
      expect(romanizer.calls, 2);
    },
  );

  test('a line holding a newline is not read as two lines', () async {
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        romanizerProvider.overrideWithValue(
          _StubRomanizer(const {'よる\nそら': LineReading(text: 'yoru sora')}),
        ),
      ],
    );
    addTearDown(container.dispose);
    final key = (trackId: null, lyrics: _lyricsOf(['よる\nそら']));
    final reading = await _readEventually(container, key);
    expect(reading!.readingForText('よる\nそら')!.text, 'yoru sora');
  });

  group('errors, cancel and reload', () {
    ProviderContainer open(Romanizer romanizer) {
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          dictCatalogProvider.overrideWithValue(_Catalog()),
          romanizerProvider.overrideWithValue(romanizer),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('an engine error keeps the lyrics and is not retried', () async {
      final romanizer = _HeldRomanizer()..error = StateError('too large');
      final container = open(romanizer);
      const line = '夜空（よぞら）の星';
      final key = (trackId: null, lyrics: _lyricsOf([line]));

      final reading = await _readEventually(container, key);
      expect(reading!.readingForText(line)!.ruby.single.text, 'よぞら');
      await pumpEventQueue();
      expect(romanizer.tokens, hasLength(1));
    });

    test('leaving the song cancels its read', () async {
      final romanizer = _HeldRomanizer()..gate = Completer<void>();
      final container = open(romanizer);
      final key = (trackId: null, lyrics: _lyricsOf(['夜空の星']));
      final sub = container.listen(lyricsReadingProvider(key), (_, _) {});
      await pumpEventQueue();
      expect(romanizer.tokens.single!.isCancelled, isFalse);

      sub.close();
      await pumpEventQueue();
      expect(romanizer.tokens.single!.isCancelled, isTrue);
      romanizer.gate!.complete();
    });

    test('a reload keeps the shown reading until the new one', () async {
      final romanizer = _HeldRomanizer();
      final catalog = _Catalog();
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          dictCatalogProvider.overrideWithValue(catalog),
          romanizerProvider.overrideWithValue(romanizer),
        ],
      );
      addTearDown(container.dispose);
      const line = 'よぞらのほし';
      final key = (trackId: null, lyrics: _lyricsOf([line]));
      final seen = <String?>[];
      container.listen(
        lyricsReadingProvider(key),
        (_, v) => seen.add(v.asData?.value?.readingForText(line)?.text),
      );
      await pumpEventQueue();

      romanizer.gate = Completer<void>();
      catalog.setJa(const DictDownloaded(sizeBytes: 1, version: 'a'));
      await pumpEventQueue();
      expect(romanizer.tokens, hasLength(2));
      romanizer.gate!.complete();
      await pumpEventQueue();
      expect(seen, isNot(contains(null)));

      // The same words loaded again are not read again.
      final reloaded = (trackId: null, lyrics: _lyricsOf([line]));
      final now = container.listen(lyricsReadingProvider(reloaded), (_, _) {});
      expect(now.read().asData?.value?.readingForText(line)?.text, 'read');
      expect(romanizer.tokens, hasLength(2));
    });
  });

  group('the track language tag', () {
    const line = '星空';
    const sent = LineReading(
      ruby: [RubySpan(start: 0, end: 2, text: 'sing1 hung1')],
      text: 'sing hung',
    );
    Future<(ReadingLang?, ReadingLang?, List<ReadingLang>, LyricsReading?)>
    read(String? language, {int guessed = 0, String? plugin}) async {
      final db = openTestDb();
      addTearDown(db.close);
      final track = await addTrack(
        db,
        await addSource(db),
        locator: 'song.flac',
      );
      await db.customStatement(
        'UPDATE tracks SET language = ?, language_detected = ? WHERE id = ?',
        [language, guessed, track],
      );
      final romanizer = _LangRomanizer();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          dictionariesPublishedProvider.overrideWithValue(true),
          dictCatalogProvider.overrideWithValue(FakeDictCatalog(const {})),
          romanizerProvider.overrideWithValue(romanizer),
        ],
      );
      addTearDown(container.dispose);
      final words = _lyricsOf([line]);
      final key = (
        trackId: TrackId(track),
        lyrics: plugin == null
            ? words
            : Lyrics(
                lines: words.lines,
                synced: true,
                origin: LyricsOrigin.online,
                online: OnlineLyricsRef(
                  providerId: 'p',
                  providerName: 'Plugin',
                  remoteId: 'r',
                  how: OnlineHow.values.first,
                  reading: LyricsReading(
                    source: const PluginReadingSource(installId: 'p'),
                    language: plugin,
                    byText: const {line: sent},
                  ),
                ),
              ),
      );
      final prompt = container.listen(lyricsDictPromptProvider(key), (_, _) {});
      addTearDown(prompt.close);
      final shown = container.listen(
        lyricsDetectedLangProvider(key),
        (_, _) {},
      );
      addTearDown(shown.close);
      final reading = await _readEventually(container, key);
      await pumpEventQueue();
      return (shown.read(), prompt.read(), romanizer.asked, reading);
    }

    test(
      'jpn reads Han as Japanese, in the block and the prompt too',
      () async {
        final (lang, prompt, asked, _) = await read('jpn');
        expect(lang, ReadingLang.ja);
        expect(prompt, ReadingLang.ja);
        expect(asked, [ReadingLang.ja]);
      },
    );

    test('yue is not read on the device', () async {
      final (lang, prompt, asked, reading) = await read('yue');
      // The Han fonts stay.
      expect(lang, ReadingLang.zh);
      expect(reading, isNull);
      expect(prompt, isNull);
      expect(asked, isEmpty);
    });

    for (final plugin in ['ja', 'zh', 'yue']) {
      test('yue shows the $plugin plugin reading as sent', () async {
        final (lang, prompt, asked, reading) = await read(
          'yue',
          plugin: plugin,
        );
        expect(lang, ReadingLang.zh);
        expect(prompt, isNull);
        expect(asked, isEmpty);
        // Chinese shows no ruby by default: as sent keeps it.
        expect(reading!.readingForText(line), sent);
      });
    }

    for (final (tag, expected) in [
      ('eng', ReadingLang.ja),
      (null, ReadingLang.ja),
      ('cmn', ReadingLang.zh),
      ('zho', ReadingLang.zh),
    ]) {
      test('tag $tag beside a Japanese plugin reads $expected', () async {
        final (lang, _, asked, _) = await read(tag, plugin: 'ja');
        expect(lang, expected);
        expect(asked, [expected]);
      });
    }

    test('a language the app only guessed is not trusted', () async {
      final (lang, prompt, asked, _) = await read('jpn', guessed: 1);
      expect(lang, ReadingLang.zh);
      expect(prompt, ReadingLang.zh);
      expect(asked, [ReadingLang.zh]);
    });
  });

  group('plugin readings', () {
    const line = '夜空の星';
    const other = '海の風';
    const engineRuby = RubySpan(start: 0, end: 2, text: 'よぞら');

    Future<LyricsReading?> read(
      Lyrics lyrics, {
      ReadingSourceMode source = ReadingSourceMode.auto,
    }) async {
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          romanizerProvider.overrideWithValue(
            _StubRomanizer({
              line: const LineReading(ruby: [engineRuby], text: 'engine'),
              other: const LineReading(text: 'umi no kaze'),
            }),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(readingSourceProvider.notifier).set(source);
      return _readEventually(container, (trackId: null, lyrics: lyrics));
    }

    // A kept copy, resolved the way the app resolves it.
    Lyrics pinned({
      List<String> words = const [line, other],
      String language = 'ja-Latn',
      Map<String, LineReading> byText = const {
        line: LineReading(text: 'plugin'),
      },
    }) {
      final text = OnlineText(
        _lyricsOf(words).lines,
        synced: true,
        reading: LyricsReading(
          source: const PluginReadingSource(installId: 'p'),
          language: language,
          byText: byText,
        ),
      );
      final resolution = resolveTrackLyrics(
        choice: null,
        pin: OnlinePick(
          providerId: 'p',
          providerName: 'Plugin',
          remoteId: 'r',
          text: text,
        ),
        local: null,
        cache: const [],
        sources: const [],
        autoOn: false,
        autoSearchable: false,
        now: DateTime(2026),
      );
      return (resolution.state as LyricsShown).lyrics;
    }

    test('win per part, the engine fills the rest', () async {
      final reading = (await read(pinned()))!;
      expect(reading.readingForText(line)!.text, 'plugin');
      expect(reading.readingForText(line)!.ruby, const [engineRuby]);
      expect(reading.readingForText(other)!.text, 'umi no kaze');
      expect(reading.source, isA<CombinedReadingSource>());
    });

    test('name the language of Han-only lyrics, furigana kept', () async {
      const words = '星空';
      final reading = await read(
        pinned(
          words: const [words],
          language: 'jpn',
          byText: const {
            words: LineReading(
              ruby: [RubySpan(start: 0, end: 2, text: 'ほしぞら')],
              text: 'hoshizora',
            ),
          },
        ),
      );
      // Chinese, the guess without the plugin, shows no ruby by default.
      expect(reading!.readingForText(words)!.ruby.single.text, 'ほしぞら');
      expect(reading.readingForText(words)!.text, 'hoshizora');
    });

    test('are left out for on-device only', () async {
      final reading = (await read(
        pinned(),
        source: ReadingSourceMode.onDeviceOnly,
      ))!;
      expect(reading.readingForText(line)!.text, 'engine');
      expect(reading.source, isA<EngineReadingSource>());
    });
  });

  group('lyricsDictPromptProvider', () {
    test(
      'prompts once for ja/zh with Han when dictionary not downloaded',
      () async {
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            dictionariesPublishedProvider.overrideWithValue(true),
            dictCatalogProvider.overrideWithValue(FakeDictCatalog(const {})),
          ],
        );
        addTearDown(container.dispose);

        final jaKanjiKey = (trackId: null, lyrics: _lyricsOf(['夜空に光る星']));
        final sub = container.listen(
          lyricsDictPromptProvider(jaKanjiKey),
          (_, _) {},
        );
        addTearDown(sub.close);
        await pumpEventQueue();
        expect(sub.read(), ReadingLang.ja);

        // Dismissing hides the prompt permanently.
        await container
            .read(readingJaDictPromptDismissedProvider.notifier)
            .set(true);
        expect(sub.read(), isNull);

        // Kana-only Japanese and Korean never prompt.
        final kanaKey = (trackId: null, lyrics: _lyricsOf(['さよなら また あした']));
        final koKey = (trackId: null, lyrics: _lyricsOf(['별이 빛나는 밤']));
        expect(container.read(lyricsDictPromptProvider(kanaKey)), isNull);
        expect(container.read(lyricsDictPromptProvider(koKey)), isNull);
      },
    );

    test('hides prompt once dictionary is downloaded', () async {
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          dictionariesPublishedProvider.overrideWithValue(true),
          dictCatalogProvider.overrideWithValue(
            FakeDictCatalog({
              ReadingLang.ja: const DictDownloaded(sizeBytes: 1024),
            }),
          ),
        ],
      );
      addTearDown(container.dispose);

      final jaKey = (trackId: null, lyrics: _lyricsOf(['夜空に光る星']));
      final sub = container.listen(lyricsDictPromptProvider(jaKey), (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();
      expect(sub.read(), isNull);
    });

    test(
      'hides prompt when all Han characters already have ruby readings',
      () async {
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            dictionariesPublishedProvider.overrideWithValue(true),
            dictCatalogProvider.overrideWithValue(FakeDictCatalog(const {})),
          ],
        );
        addTearDown(container.dispose);

        // Every kanji has an inline bracketed ruby reading -> no prompt.
        final fullyAnnotatedKey = (
          trackId: null,
          lyrics: _lyricsOf(['夜空（よぞら）に光（ひか）る星（ほし）', 'さよなら また あした']),
        );
        final fullSub = container.listen(
          lyricsDictPromptProvider(fullyAnnotatedKey),
          (_, _) {},
        );
        addTearDown(fullSub.close);
        await pumpEventQueue();
        expect(fullSub.read(), isNull);

        // Partially annotated line still has uncovered kanji (光, 星) -> prompt.
        final partialKey = (trackId: null, lyrics: _lyricsOf(['夜空（よぞら）に光る星']));
        final partialSub = container.listen(
          lyricsDictPromptProvider(partialKey),
          (_, _) {},
        );
        addTearDown(partialSub.close);
        await pumpEventQueue();
        expect(partialSub.read(), ReadingLang.ja);
      },
    );

    test('prompts once for lyrics with Han, also after reopening', () async {
      final store = MemorySettingsStore();
      ProviderContainer open() {
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(store),
            dictCatalogProvider.overrideWithValue(FakeDictCatalog(const {})),
          ],
        );
        addTearDown(container.dispose);
        return container;
      }

      Future<ReadingLang?> prompt(ProviderContainer container) async {
        final sub = container.listen(
          lyricsDictPromptProvider((
            trackId: null,
            lyrics: _lyricsOf(['月亮照亮小路']),
          )),
          (_, _) {},
        );
        addTearDown(sub.close);
        await pumpEventQueue();
        return sub.read();
      }

      final first = open();
      expect(await prompt(first), ReadingLang.zh);
      await first.read(readingZhDictPromptDismissedProvider.notifier).set(true);
      expect(await prompt(first), isNull);
      expect(await prompt(open()), isNull);
    });

    test('hides prompt while dictionaries are unpublished', () async {
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          dictionariesPublishedProvider.overrideWithValue(false),
          dictCatalogProvider.overrideWithValue(FakeDictCatalog(const {})),
        ],
      );
      addTearDown(container.dispose);

      final jaKanjiKey = (trackId: null, lyrics: _lyricsOf(['夜空に光る星']));
      final sub = container.listen(
        lyricsDictPromptProvider(jaKanjiKey),
        (_, _) {},
      );
      addTearDown(sub.close);
      await pumpEventQueue();
      expect(sub.read(), isNull);
    });
  });
}
