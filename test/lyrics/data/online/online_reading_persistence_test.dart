import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/data/lyrics_parse_jobs.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/data/online/online_lyrics_commands.dart';
import 'package:hilody/src/lyrics/data/online/online_row_mapper.dart';
import 'package:hilody/src/lyrics/data/online/own_source_store.dart';
import 'package:hilody/src/lyrics/data/online/pin_store.dart';
import 'package:hilody/src/lyrics/data/online/reject_store.dart';
import 'package:hilody/src/lyrics/data/online/store_result.dart';
import 'package:hilody/src/lyrics/data/reading/ruby_json_codec.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/candidate_reader.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/domain/online/online_resolution.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:logging/logging.dart';

import '../../../database/support/test_db.dart';
import '../../support/online_lookup_rig.dart'
    show LookupRig, fakeSource, songTarget;

LyricsBody _sampleBody({String providerId = 'p1'}) => readLyricsOutput(
  jsonEncode({
    'type': 'lrc',
    'data': '[00:01.00] 朝の空\n[00:05.00] 風が吹く',
    'romanized': {
      'language': 'ja-Latn',
      'data': '[00:01.00] asa no sora\n[00:05.00] kaze ga fuku',
    },
    'ruby': [
      {
        'text': '朝の空',
        'segments': [
          {'text': '朝', 'ruby': 'あさ'},
          {'text': 'の'},
          {'text': '空', 'ruby': 'そら'},
        ],
      },
    ],
  }),
  providerId: providerId,
)!;

String _largeSyncedLyrics() {
  final buf = StringBuffer();
  for (var i = 0; i < 600; i++) {
    final m = (i ~/ 60).toString().padLeft(2, '0');
    final s = (i % 60).toString().padLeft(2, '0');
    buf.writeln('[$m:$s.00] line $i with enough text to pass sixteen KiB');
  }
  return buf.toString();
}

void main() {
  group('ruby_json_codec', () {
    test('round-trips trimmed map and drops invalid or empty entries', () {
      final json = encodeRubyJson({
        '朝の空': const LineReading(
          ruby: [
            RubySpan(start: 0, end: 1, text: 'あさ'),
            RubySpan(start: 2, end: 3, text: 'そら'),
          ],
          text: 'ignored in ruby_json',
        ),
        '風が吹く': const LineReading(text: 'no ruby spans'),
        '  朝の空  ': const LineReading(
          ruby: [RubySpan(start: 0, end: 1, text: 'other')],
        ),
      });
      expect(json, isNotNull);
      final decoded = decodeRubyJson(json);
      expect(decoded.keys, ['朝の空']);
      expect(decoded['朝の空']!.ruby, const [
        RubySpan(start: 0, end: 1, text: 'あさ'),
        RubySpan(start: 2, end: 3, text: 'そら'),
      ]);
      expect(decoded['朝の空']!.text, isNull);
    });

    test('returns empty map on malformed, blank, or oversized json', () {
      expect(decodeRubyJson(null), isEmpty);
      expect(decodeRubyJson('  '), isEmpty);
      expect(decodeRubyJson('{broken'), isEmpty);
      expect(decodeRubyJson('[]'), isEmpty);
      expect(
        decodeRubyJson('{"朝の空":{"ruby":[{"start":0,"end":99,"text":"x"}]}}'),
        isEmpty,
      );
      final overDbCap =
          '{"a":{"ruby":[{"start":0,"end":1,"text":"${'x' * maxStoredRubyJsonBytes}"}]}}';
      expect(storedRubyJsonTooLarge(overDbCap), isTrue);
      expect(decodeRubyJson(overDbCap), isEmpty);
    });

    test('R2: logs warning when dropping ruby_json over 2 MiB cap', () async {
      final logs = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(sub.cancel);

      final hugeText = 'x' * (maxStoredRubyJsonBytes + 16);
      final encoded = encodeRubyJson({
        'a': LineReading(ruby: [RubySpan(start: 0, end: 1, text: hugeText)]),
      });
      expect(encoded, isNull);
      expect(
        logs.where((r) => r.loggerName == 'hilody.lyrics.ruby_json'),
        hasLength(1),
      );
      expect(logs.last.level, Level.WARNING);

      final overRaw = '{"a":{"ruby":[{"start":0,"end":1,"text":"$hugeText"}]}}';
      expect(decodeRubyJson(overRaw), isEmpty);
      expect(
        logs.where((r) => r.loggerName == 'hilody.lyrics.ruby_json'),
        hasLength(2),
      );

      final prepared = await prepareLyricsPayload(
        plainText: 'a',
        rubyJson: overRaw,
        run: <R>(f) async => await f(),
      );
      expect(prepared, isNotNull);
      expect(prepared!.plainText, 'a');
      expect(prepared.rubyJson, isNull);
      final storeWarnings = logs
          .where((r) => r.loggerName == 'hilody.lyrics.store')
          .toList();
      expect(storeWarnings, hasLength(1));
      expect(storeWarnings.single.level, Level.WARNING);
    });
  });

  group('cache, pin, commands, stats, and mapper round-trips', () {
    late AppDatabase db;
    late TrackId track;
    late PinStore pins;
    late OnlineCacheStore cache;
    late RejectStore rejects;
    late OnlineLyricsCommands commands;
    OnlineLyricsRef? shown;
    ({SourceItem item, String name})? own;

    const ownItem = SourceItem(
      installId: 'own',
      account: null,
      itemId: 'item-1',
    );

    setUp(() async {
      db = openTestDb();
      track = TrackId(
        await addTrack(db, await addSource(db), locator: 'song.flac'),
      );
      pins = PinStore(db);
      cache = OnlineCacheStore(db);
      rejects = RejectStore(db);
      shown = null;
      own = (item: ownItem, name: 'Own Stream');
      commands = OnlineLyricsCommands(
        db: db,
        pins: pins,
        cache: cache,
        rejects: rejects,
        now: () => 5000,
        shownOnline: (_) => shown,
        cacheKeyOf: (_, provider) =>
            provider == 'own' ? ownItem.cacheKey : 'k1',
        onRejected: (_) {},
        playingOf: (_) => own,
        run: <R>(f) async => await f(),
      );
    });
    tearDown(() => db.close());

    test('keep ("Dùng bản này") preserves romanized and ruby', () async {
      final body = _sampleBody(providerId: 'p1');
      final candidate = LyricsCandidate(
        providerId: 'p1',
        remoteId: 'r1',
        title: 'Asa',
        artist: 'Artist',
        body: body,
      );
      expect(
        await commands.keep(track, candidate, providerName: 'Plugin One'),
        StoreResult.stored,
      );

      final pinRow = (await pins.read(track))!;
      expect(pinRow.romanizedText, body.romanizedText);
      expect(pinRow.romanizedLanguage, 'ja-Latn');
      expect(pinRow.rubyJson, isNotNull);

      final pick = await pickOfRow(pinRow, <R>(f) async => await f());
      final resolved = resolveTrackLyrics(
        choice: null,
        pin: pick,
        local: null,
        cache: const [],
        sources: const [],
        autoOn: true,
        autoSearchable: true,
        now: DateTime.fromMillisecondsSinceEpoch(6000),
      );
      final reading = resolved.pluginReading!;
      expect(
        reading.source,
        const PluginReadingSource(installId: 'p1', pluginName: 'Plugin One'),
      );
      expect(reading.language, 'ja-Latn');
      expect(reading.readingForText('朝の空')?.text, 'asa no sora');
      expect(reading.readingForText('朝の空')?.ruby, const [
        RubySpan(start: 0, end: 1, text: 'あさ'),
        RubySpan(start: 2, end: 3, text: 'そら'),
      ]);
      expect(reading.readingForText('風が吹く')?.text, 'kaze ga fuku');
    });

    test('keepAuto ("Giữ bản này") copies romanized and ruby from cache to pin', () async {
      final body = _sampleBody(providerId: 'p1');
      final rubyJson = encodeReadingRubyJson(body.reading);
      await cache.putFound(
        'k1',
        'p1',
        remoteId: 'r1',
        syncedText: body.syncedLrc,
        romanizedText: body.romanizedText,
        romanizedLanguage: body.romanizedLanguage,
        rubyJson: rubyJson,
        now: 1000,
        run: <R>(f) async => await f(),
      );
      // Check cache resolution also carries the plugin reading with pluginName.
      final row = (await cache.readFresh('k1', now: 2000)).single;
      final entry = await entryOfRow(row, <R>(f) async => await f());
      const sources = [
        LyricsSource(
          id: 'p1',
          name: 'Plugin One',
          version: 1,
          origin: LyricsSourceOrigin.repo,
          enabled: true,
        ),
      ];
      final cachedRes = resolveTrackLyrics(
        choice: null,
        pin: null,
        local: null,
        cache: [entry],
        sources: sources,
        autoOn: true,
        autoSearchable: true,
        now: DateTime.fromMillisecondsSinceEpoch(2000),
      );
      expect(
        cachedRes.pluginReading!.source,
        const PluginReadingSource(installId: 'p1', pluginName: 'Plugin One'),
      );
      expect(
        cachedRes.pluginReading!.readingForText('朝の空')?.ruby,
        hasLength(2),
      );

      shown = (cachedRes.state as LyricsShown).lyrics.online;
      expect(await commands.keepAuto(track), StoreResult.stored);
      final pin = (await pins.read(track))!;
      expect(pin.romanizedText, body.romanizedText);
      expect(pin.romanizedLanguage, 'ja-Latn');
      expect(pin.rubyJson, rubyJson);
    });

    test(
      'keepPlaying and storePlaying preserve romanized and ruby on own source',
      () async {
        final body = _sampleBody(providerId: 'own');
        final snap = await commands.snapshotChoice(track);
        final res = await commands.storePlaying(
          track,
          ownItem,
          'Own Stream',
          body,
          use: true,
          since: snap,
        );
        expect(res, PlayingStore.used);

        final cached = (await cache.readFresh(
          ownItem.cacheKey,
          now: 6000,
        )).single;
        final pinned = (await pins.read(track))!;
        expect(cached.romanizedText, body.romanizedText);
        expect(cached.romanizedLanguage, 'ja-Latn');
        expect(cached.rubyJson, isNotNull);
        expect(pinned.romanizedText, body.romanizedText);
        expect(pinned.romanizedLanguage, 'ja-Latn');
        expect(pinned.rubyJson, cached.rubyJson);

        // Clear pin and re-keep via keepPlaying from cache row.
        await pins.clear(track);
        expect(await commands.keepPlaying(track), StoreResult.stored);
        final repinned = (await pins.read(track))!;
        expect(repinned.romanizedText, body.romanizedText);
        expect(repinned.romanizedLanguage, 'ja-Latn');
        expect(repinned.rubyJson, cached.rubyJson);
      },
    );

    test(
      're-pinning and replacing found cache rows clear old ruby and romanized',
      () async {
        final withRuby = _sampleBody(providerId: 'p1');
        final rubyJson = encodeReadingRubyJson(withRuby.reading);

        await cache.putFound(
          'k1',
          'p1',
          remoteId: 'r1',
          syncedText: withRuby.syncedLrc,
          romanizedText: withRuby.romanizedText,
          romanizedLanguage: withRuby.romanizedLanguage,
          rubyJson: rubyJson,
          now: 1000,
          run: <R>(f) async => await f(),
        );
        await cache.putFound(
          'k1',
          'p1',
          remoteId: 'r2',
          plainText: 'new lyrics without reading',
          now: 2000,
          run: <R>(f) async => await f(),
        );
        final replacedCache = (await cache.readFresh('k1', now: 3000)).single;
        expect(replacedCache.remoteId, 'r2');
        expect(replacedCache.romanizedText, isNull);
        expect(replacedCache.romanizedLanguage, isNull);
        expect(replacedCache.rubyJson, isNull);

        // Pin with ruby, then re-pin without ruby.
        await pins.put(
          track,
          providerId: 'p1',
          providerName: 'P1',
          remoteId: 'r1',
          syncedText: withRuby.syncedLrc,
          romanizedText: withRuby.romanizedText,
          romanizedLanguage: withRuby.romanizedLanguage,
          rubyJson: rubyJson,
          now: 1000,
          run: <R>(f) async => await f(),
        );
        expect((await pins.read(track))!.rubyJson, isNotNull);

        await pins.put(
          track,
          providerId: 'p2',
          providerName: 'P2',
          remoteId: 'r2',
          plainText: 'replacement lyrics',
          now: 2000,
          run: <R>(f) async => await f(),
        );
        final repinned = (await pins.read(track))!;
        expect(repinned.providerId, 'p2');
        expect(repinned.romanizedText, isNull);
        expect(repinned.romanizedLanguage, isNull);
        expect(repinned.rubyJson, isNull);
      },
    );

    test('putNotFound over a found row with readings clears reading columns to NULL', () async {
      final body = _sampleBody(providerId: 'p1');
      await cache.putFound(
        'k1',
        'p1',
        remoteId: 'r1',
        syncedText: body.syncedLrc,
        romanizedText: body.romanizedText,
        romanizedLanguage: body.romanizedLanguage,
        rubyJson: encodeReadingRubyJson(body.reading),
        now: 1000,
        run: <R>(f) async => await f(),
      );

      // Overwriting found -> not_found must null all body & reading columns
      // or the DB CHECK constraint rejects the write.
      await cache.putNotFound('k1', 'p1', now: 2000);
      final row = (await cache.readFresh('k1', now: 2000)).single;
      expect(row.status, OnlineLyricsStatus.notFound);
      expect(row.remoteId, isNull);
      expect(row.syncedText, isNull);
      expect(row.plainText, isNull);
      expect(row.instrumental, isFalse);
      expect(row.romanizedText, isNull);
      expect(row.romanizedLanguage, isNull);
      expect(row.rubyJson, isNull);
    });

    test('statsByProvider includes romanized and ruby UTF-8 bytes', () async {
      final body = _sampleBody(providerId: 'p1');
      final rubyJson = encodeReadingRubyJson(body.reading)!;
      await cache.putFound(
        'k1',
        'p1',
        remoteId: 'r1',
        syncedText: body.syncedLrc,
        romanizedText: body.romanizedText,
        romanizedLanguage: body.romanizedLanguage,
        rubyJson: rubyJson,
        now: 1000,
        run: <R>(f) async => await f(),
      );
      final stats = (await cache.statsByProvider())['p1']!;
      final expectedBytes =
          utf8.encode(body.syncedLrc!).length +
          utf8.encode(body.romanizedText!).length +
          utf8.encode(body.romanizedLanguage!).length +
          utf8.encode(rubyJson).length;
      expect(stats.rows, 1);
      expect(stats.bytes, expectedBytes);
    });

    test('online_row_mapper counts romanized and ruby sizes toward isolate threshold', () async {
      final bigRom = 'a' * (lyricsIsolateThreshold + 100);
      await cache.putFound(
        'k1',
        'p1',
        remoteId: 'r1',
        plainText: '朝の空',
        romanizedText: bigRom,
        romanizedLanguage: 'ja-Latn',
        now: 1000,
        run: <R>(f) async => await f(),
      );
      final row = (await cache.readFresh('k1', now: 2000)).single;
      var isolateCalls = 0;
      final entry = await entryOfRow(row, <R>(f) async {
        isolateCalls++;
        return await f();
      });
      expect(isolateCalls, 1);
      expect(entry.reading!.readingForText('朝の空')?.text, bigRom);

      // Also verify rubyJson alone pushes pickOfRow over the threshold.
      final bigRubyEntries = <String, LineReading>{
        '朝の空': const LineReading(
          ruby: [RubySpan(start: 0, end: 1, text: 'あさ')],
        ),
        for (var i = 0; i < 400; i++)
          '朝の空$i': const LineReading(
            ruby: [RubySpan(start: 0, end: 1, text: 'あさ')],
          ),
      };
      final bigRubyJson = encodeRubyJson(bigRubyEntries)!;
      expect(bigRubyJson.length, greaterThan(lyricsIsolateThreshold));
      await pins.put(
        track,
        providerId: 'p1',
        providerName: 'P1',
        remoteId: 'r1',
        plainText: '朝の空',
        romanizedLanguage: 'ja',
        rubyJson: bigRubyJson,
        now: 1000,
        run: <R>(f) async => await f(),
      );
      var pinIsolateCalls = 0;
      final pinRow = (await pins.read(track))!;
      final pick = await pickOfRow(pinRow, <R>(f) async {
        pinIsolateCalls++;
        return await f();
      });
      expect(pinIsolateCalls, 1);
      expect(pick.reading!.readingForText('朝の空')?.hasRuby, isTrue);
    });

    test('storeOwnFound forwards romanized and ruby from LyricsBody', () async {
      final body = _sampleBody(providerId: 'own');
      final ok = await storeOwnFound(
        cache,
        ownItem,
        body,
        now: 1000,
        run: <R>(f) async => await f(),
      );
      expect(ok, isTrue);
      final row = (await cache.readFresh(ownItem.cacheKey, now: 2000)).single;
      expect(row.romanizedText, body.romanizedText);
      expect(row.romanizedLanguage, 'ja-Latn');
      expect(row.rubyJson, encodeReadingRubyJson(body.reading));
    });

    test(
      'LookupWalk caches romanized and ruby returned by a lyrics plugin',
      () async {
        final rig = LookupRig();
        addTearDown(rig.dispose);
        rig.sources = [fakeSource('p1')];
        rig.runner.answer(
          'p1',
          'search',
          RunOk(
            jsonEncode([
              {
                'id': 'r1',
                'title': 'Song',
                'artist': 'Artist',
                'durationMs': 200000,
                'lyrics': '[00:01.00] 朝の空\n[00:05.00] 風が吹く',
                'romanized': {
                  'language': 'ja-Latn',
                  'data': '[00:01.00] asa no sora\n[00:05.00] kaze ga fuku',
                },
                'ruby': [
                  {
                    'text': '朝の空',
                    'segments': [
                      {'text': '朝', 'ruby': 'あさ'},
                      {'text': 'の'},
                      {'text': '空', 'ruby': 'そら'},
                    ],
                  },
                ],
              },
            ]),
          ),
        );

        final target = songTarget();
        final watch = rig.lookups.watch(target);
        addTearDown(watch.release);
        await rig.settle();

        final resolved = await rig.resolve(target);
        final reading = resolved.pluginReading!;
        expect(
          reading.source,
          const PluginReadingSource(installId: 'p1', pluginName: 'p1'),
        );
        expect(reading.language, 'ja-Latn');
        expect(reading.readingForText('朝の空')?.text, 'asa no sora');
        expect(reading.readingForText('朝の空')?.ruby, hasLength(2));
      },
    );

    test(
      'R2: 17,000-segment ruby survives cache, pin, and mapper round-trip',
      () async {
        const segmentCount = 17000;
        final line = 'a' * segmentCount;
        final rawRuby = [
          {
            'text': line,
            'segments': [
              for (var i = 0; i < segmentCount; i++) {'text': 'a', 'ruby': 'b'},
            ],
          },
        ];
        final rawRubyJson = jsonEncode(rawRuby);
        expect(utf8.encode(rawRubyJson).length, lessThan(maxRubyBytes));

        final body = readLyricsOutput(
          jsonEncode({'type': 'txt', 'data': line, 'ruby': rawRuby}),
          providerId: 'p1',
        )!;
        expect(
          body.reading!.readingForText(line)!.ruby,
          hasLength(segmentCount),
        );

        final storedRubyJson = encodeReadingRubyJson(body.reading);
        expect(storedRubyJson, isNotNull);
        // Expanded offset JSON exceeds the 512 KiB plugin cap but stays within
        // the 2 MiB DB cap.
        expect(utf8.encode(storedRubyJson!).length, greaterThan(maxRubyBytes));
        expect(
          utf8.encode(storedRubyJson).length,
          lessThan(maxStoredRubyJsonBytes),
        );

        // Cache round-trip via entryOfRow.
        expect(
          await cache.putFound(
            'k-dense',
            'p1',
            remoteId: 'r-dense',
            plainText: body.plain,
            romanizedLanguage: body.romanizedLanguage,
            rubyJson: storedRubyJson,
            now: 1000,
            run: <R>(f) async => await f(),
          ),
          StoreResult.stored,
        );
        final cachedRow = (await cache.readFresh('k-dense', now: 2000)).single;
        expect(cachedRow.rubyJson, storedRubyJson);
        final entry = await entryOfRow(cachedRow, <R>(f) async => await f());
        final cachedSpans = entry.reading!.readingForText(line)!.ruby;
        expect(cachedSpans, hasLength(segmentCount));
        expect(cachedSpans.first, const RubySpan(start: 0, end: 1, text: 'b'));
        expect(
          cachedSpans.last,
          const RubySpan(start: segmentCount - 1, end: segmentCount, text: 'b'),
        );

        // Pin round-trip via keep + pickOfRow.
        expect(
          await commands.keep(
            track,
            LyricsCandidate(
              providerId: 'p1',
              remoteId: 'r-dense',
              title: 'Dense',
              artist: 'Artist',
              body: body,
            ),
            providerName: 'P1',
          ),
          StoreResult.stored,
        );
        final pinRow = (await pins.read(track))!;
        expect(pinRow.rubyJson, storedRubyJson);
        final pick = await pickOfRow(pinRow, <R>(f) async => await f());
        final pinnedSpans = pick.reading!.readingForText(line)!.ruby;
        expect(pinnedSpans, hasLength(segmentCount));
        expect(pinnedSpans.first, const RubySpan(start: 0, end: 1, text: 'b'));
        expect(
          pinnedSpans.last,
          const RubySpan(start: segmentCount - 1, end: segmentCount, text: 'b'),
        );
      },
    );
  });

  group('audit regressions (08-R09, 08-02)', () {
    test('08-R09: rejects >1 MiB text before parsing and prepares payload before opening transaction', () async {
      final db = _SpyDatabase();
      addTearDown(db.close);
      final track = TrackId(
        await addTrack(db, await addSource(db), locator: 'big.flac'),
      );
      final pins = _SpyPinStore(db);
      final cache = _SpyCacheStore(db);
      final rejects = RejectStore(db);

      final events = <String>[];
      var runCalls = 0;
      var runSawTransaction = false;
      Future<R> countingRun<R>(FutureOr<R> Function() f) async {
        runCalls++;
        if (db.inTransaction) runSawTransaction = true;
        events.add('run');
        return await f();
      }

      const ownItem = SourceItem(
        installId: 'own',
        account: null,
        itemId: 'i-own',
      );
      OnlineLyricsRef? shown;
      ({SourceItem item, String name})? own = (item: ownItem, name: 'Own');

      PreparedLyricsPayload? prepared;
      final commands = OnlineLyricsCommands(
        prepare:
            ({
              required syncedText,
              required plainText,
              required instrumental,
              required romanizedText,
              required romanizedLanguage,
              required rubyJson,
              required run,
            }) async {
              prepared = await prepareLyricsPayload(
                syncedText: syncedText,
                plainText: plainText,
                instrumental: instrumental,
                romanizedText: romanizedText,
                romanizedLanguage: romanizedLanguage,
                rubyJson: rubyJson,
                run: run,
              );
              return prepared;
            },
        db: db,
        pins: pins,
        cache: cache,
        rejects: rejects,
        now: () => 5000,
        shownOnline: (_) => shown,
        cacheKeyOf: (_, provider) =>
            provider == 'own' ? ownItem.cacheKey : 'k1',
        onRejected: (_) {},
        playingOf: (_) => own,
        run: <R>(f) => countingRun<R>(f),
      );

      // Oversized (> 1 MiB) must be rejected BEFORE any parse offload.
      final tooBig = 'x' * (maxLyricsTextBytes + 1);
      expect(
        await cache.putFound(
          'k1',
          'p1',
          remoteId: 'r1',
          plainText: tooBig,
          now: 1,
          run: <R>(f) => countingRun<R>(f),
        ),
        StoreResult.notStored,
      );
      expect(
        await pins.put(
          track,
          providerId: 'p1',
          providerName: 'P1',
          remoteId: 'r1',
          plainText: tooBig,
          now: 1,
          run: <R>(f) => countingRun<R>(f),
        ),
        StoreResult.notStored,
      );
      expect(runCalls, 0);

      final bigValid = _largeSyncedLyrics();
      expect(bigValid.length, greaterThan(lyricsIsolateThreshold));

      // 1. keep: prepares BEFORE transaction, passes exact prepared object to pins.put.
      events.clear();
      db.events = events;
      pins.reset();
      prepared = null;
      final keepRes = await commands.keep(
        track,
        LyricsCandidate(
          providerId: 'p1',
          remoteId: 'r1',
          title: 'Big',
          artist: 'A',
          body: LyricsBody(syncedLrc: bigValid),
        ),
        providerName: 'P1',
      );
      expect(keepRes, StoreResult.stored);
      expect(runCalls, 1);
      expect(runSawTransaction, isFalse);
      expect(prepared, isNotNull);
      expect(pins.lastPrepared, same(prepared));
      expect(pins.lastPrepared!.syncedText, bigValid);
      expect(pins.inTransactionAtPut, isTrue);
      expect(
        events.indexOf('run'),
        lessThan(events.indexOf('tx:start')),
        reason: 'keep must prepare payload before opening transaction',
      );

      // 2. keepAuto: prepares BEFORE transaction, passes prepared object to pins.put.
      await cache.putFound(
        'k1',
        'p1',
        remoteId: 'r1',
        syncedText: bigValid,
        now: 1000,
        run: <R>(f) async => await f(),
      );
      shown = const OnlineLyricsRef(
        providerId: 'p1',
        providerName: 'P1',
        remoteId: 'r1',
        how: OnlineHow.auto,
      );
      events.clear();
      runCalls = 0;
      pins.reset();
      prepared = null;
      expect(await commands.keepAuto(track), StoreResult.stored);
      expect(runCalls, 1);
      expect(runSawTransaction, isFalse);
      expect(prepared, isNotNull);
      expect(pins.lastPrepared, same(prepared));
      expect(pins.lastPrepared!.syncedText, bigValid);
      expect(pins.inTransactionAtPut, isTrue);
      expect(
        events.indexOf('run'),
        lessThan(events.indexOf('tx:start')),
        reason: 'keepAuto must prepare payload before opening transaction',
      );

      // 3. keepPlaying: prepares BEFORE transaction, passes prepared object to pins.put.
      await cache.putFound(
        ownItem.cacheKey,
        ownItem.installId,
        remoteId: ownItem.itemId,
        syncedText: bigValid,
        now: 1000,
        run: <R>(f) async => await f(),
      );
      events.clear();
      runCalls = 0;
      pins.reset();
      prepared = null;
      expect(await commands.keepPlaying(track), StoreResult.stored);
      expect(runCalls, 1);
      expect(runSawTransaction, isFalse);
      expect(prepared, isNotNull);
      expect(pins.lastPrepared, same(prepared));
      expect(pins.lastPrepared!.syncedText, bigValid);
      expect(pins.inTransactionAtPut, isTrue);
      expect(
        events.indexOf('run'),
        lessThan(events.indexOf('tx:start')),
        reason: 'keepPlaying must prepare payload before opening transaction',
      );

      // 4. storePlaying: prepares + hashes BEFORE transaction, passes the
      // exact same prepared object to both cache.putFound and pins.put, and
      // never re-encodes ruby inside the transaction.
      await pins.clear(track);
      final countingByText = _CountingMap<String, LineReading>({
        'line 0 with enough text to pass sixteen KiB': const LineReading(
          ruby: [RubySpan(start: 0, end: 4, text: 'rain')],
        ),
      }, isInTransaction: () => db.inTransaction);
      final bodyWithRuby = LyricsBody(
        syncedLrc: bigValid,
        reading: LyricsReading(
          source: const PluginReadingSource(installId: 'own'),
          language: 'ja',
          byText: countingByText,
        ),
      );
      final snap = await commands.snapshotChoice(track);
      events.clear();
      runCalls = 0;
      pins.reset();
      cache.reset();
      final storeRes = await commands.storePlaying(
        track,
        ownItem,
        'Own',
        bodyWithRuby,
        use: true,
        since: snap,
      );
      expect(storeRes, PlayingStore.used);
      expect(runCalls, 2); // validate + hash, both outside transaction
      expect(runSawTransaction, isFalse);
      expect(
        events.lastIndexOf('run'),
        lessThan(events.indexOf('tx:start')),
        reason: 'storePlaying must finish prepare and hash before transaction',
      );
      expect(cache.lastPrepared, isNotNull);
      expect(cache.lastRubyJsonArg, isNull);
      expect(pins.lastPrepared, isNotNull);
      expect(identical(pins.lastPrepared, cache.lastPrepared), isTrue);
      expect(countingByText.entriesReadInTransaction, 0);
      expect(
        countingByText.entriesReadCount,
        2,
      ); // 2-pass exact/padded loop in single encodeRubyJson
    });

    test('R5: keepPlaying refuses without re-preparing in transaction when cache changes mid-flight', () async {
      final db = _SpyDatabase();
      addTearDown(db.close);
      final track = TrackId(
        await addTrack(db, await addSource(db), locator: 'race.flac'),
      );
      final pins = _SpyPinStore(db);
      final cache = OnlineCacheStore(db);
      final rejects = RejectStore(db);

      const ownItem = SourceItem(
        installId: 'own',
        account: null,
        itemId: 'i-race',
      );
      final bigV1 = _largeSyncedLyrics();
      final bigV2 = '$bigV1[10:01.00] changed while preparing\n';

      await cache.putFound(
        ownItem.cacheKey,
        ownItem.installId,
        remoteId: ownItem.itemId,
        syncedText: bigV1,
        now: 1000,
        run: <R>(f) async => await f(),
      );

      var runCalls = 0;
      var runInTx = false;
      final commands = OnlineLyricsCommands(
        db: db,
        pins: pins,
        cache: cache,
        rejects: rejects,
        now: () => 5000,
        shownOnline: (_) => null,
        cacheKeyOf: (_, _) => ownItem.cacheKey,
        onRejected: (_) {},
        playingOf: (_) => (item: ownItem, name: 'Own'),
        run: <R>(f) async {
          runCalls++;
          if (db.inTransaction) runInTx = true;
          // Mutate the cache row while initial prepareLyricsPayload is in
          // flight, before db.transaction opens.
          if (runCalls == 1) {
            await cache.putFound(
              ownItem.cacheKey,
              ownItem.installId,
              remoteId: ownItem.itemId,
              syncedText: bigV2,
              now: 2000,
              run: <T>(g) async => await g(),
            );
          }
          return await f();
        },
      );

      expect(await commands.keepPlaying(track), StoreResult.notStored);
      expect(runCalls, 1);
      expect(runInTx, isFalse);
      expect(pins.putCalls, 0);
      expect(await pins.read(track), isNull);
    });

    test('08-02: real Isolate.run succeeds on >16 KiB lyrics in reject and storePlaying', () async {
      final db = openTestDb();
      addTearDown(db.close);
      final track = TrackId(
        await addTrack(db, await addSource(db), locator: 'iso.flac'),
      );
      final pins = PinStore(db);
      final cache = OnlineCacheStore(db);
      final rejects = RejectStore(db);
      final big = _largeSyncedLyrics();
      expect(big.length, greaterThan(lyricsIsolateThreshold));
      final expectedHash = lyricsContentHash(
        parseOnlineText(synced: big)!.lines,
      );

      OnlineLyricsRef? shown = const OnlineLyricsRef(
        providerId: 'p1',
        providerName: 'P1',
        remoteId: 'r1',
        how: OnlineHow.auto,
      );

      // Uses default runInIsolate (real Isolate.run).
      final commands = OnlineLyricsCommands(
        db: db,
        pins: pins,
        cache: cache,
        rejects: rejects,
        now: () => 5000,
        shownOnline: (_) => shown,
        cacheKeyOf: (_, provider) => provider == 'own' ? 'own-k' : 'k1',
        onRejected: (_) {},
        playingOf: (_) => null,
      );

      await cache.putFound(
        'k1',
        'p1',
        remoteId: 'r1',
        syncedText: big,
        now: 1000,
      );
      await commands.reject(track);
      final rejected = (await rejects.list(track)).single;
      expect(rejected.contentHash, expectedHash);

      // Also exercise storePlaying with real Isolate.run on >16 KiB text.
      const item = SourceItem(installId: 'own', account: null, itemId: 'i-big');
      final snap = await commands.snapshotChoice(track);
      final stored = await commands.storePlaying(
        track,
        item,
        'Own',
        LyricsBody(syncedLrc: big),
        use: true,
        since: snap,
      );
      expect(stored, PlayingStore.used);
      expect((await pins.read(track))!.syncedText, big);
    });
  });
}

class _SpyDatabase extends AppDatabase {
  _SpyDatabase()
    : super(() {
        driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
        return NativeDatabase.memory(setup: configureConnection);
      }());

  bool inTransaction = false;
  List<String>? events;

  @override
  Future<T> transaction<T>(
    Future<T> Function() action, {
    bool requireNew = false,
  }) async {
    events?.add('tx:start');
    inTransaction = true;
    try {
      return await super.transaction(action, requireNew: requireNew);
    } finally {
      inTransaction = false;
      events?.add('tx:end');
    }
  }
}

class _SpyPinStore extends PinStore {
  _SpyPinStore(this._spyDb) : super(_spyDb);

  final _SpyDatabase _spyDb;
  int putCalls = 0;
  PreparedLyricsPayload? lastPrepared;
  bool? inTransactionAtPut;

  void reset() {
    putCalls = 0;
    lastPrepared = null;
    inTransactionAtPut = null;
  }

  @override
  Future<StoreResult> put(
    TrackId track, {
    required String providerId,
    required String providerName,
    required String remoteId,
    String? syncedText,
    String? plainText,
    bool instrumental = false,
    int? remoteDurationMs,
    String? romanizedText,
    String? romanizedLanguage,
    String? rubyJson,
    required int now,
    IsolateRunner run = runInIsolate,
    PreparedLyricsPayload? prepared,
  }) {
    putCalls++;
    lastPrepared = prepared;
    inTransactionAtPut = _spyDb.inTransaction;
    return super.put(
      track,
      providerId: providerId,
      providerName: providerName,
      remoteId: remoteId,
      syncedText: syncedText,
      plainText: plainText,
      instrumental: instrumental,
      remoteDurationMs: remoteDurationMs,
      romanizedText: romanizedText,
      romanizedLanguage: romanizedLanguage,
      rubyJson: rubyJson,
      now: now,
      run: run,
      prepared: prepared,
    );
  }
}

class _SpyCacheStore extends OnlineCacheStore {
  _SpyCacheStore(super.db);

  PreparedLyricsPayload? lastPrepared;
  String? lastRubyJsonArg;

  void reset() {
    lastPrepared = null;
    lastRubyJsonArg = null;
  }

  @override
  Future<StoreResult> putFound(
    String cacheKey,
    String providerId, {
    required String remoteId,
    String? syncedText,
    String? plainText,
    bool instrumental = false,
    int? remoteDurationMs,
    String? romanizedText,
    String? romanizedLanguage,
    String? rubyJson,
    required int now,
    IsolateRunner run = runInIsolate,
    PreparedLyricsPayload? prepared,
  }) {
    lastPrepared = prepared;
    lastRubyJsonArg = rubyJson;
    return super.putFound(
      cacheKey,
      providerId,
      remoteId: remoteId,
      syncedText: syncedText,
      plainText: plainText,
      instrumental: instrumental,
      remoteDurationMs: remoteDurationMs,
      romanizedText: romanizedText,
      romanizedLanguage: romanizedLanguage,
      rubyJson: rubyJson,
      now: now,
      run: run,
      prepared: prepared,
    );
  }
}

class _CountingMap<K, V> extends MapBase<K, V> {
  _CountingMap(this._inner, {required this.isInTransaction});

  final Map<K, V> _inner;
  final bool Function() isInTransaction;
  int entriesReadCount = 0;
  int entriesReadInTransaction = 0;

  @override
  Iterable<MapEntry<K, V>> get entries {
    entriesReadCount++;
    if (isInTransaction()) entriesReadInTransaction++;
    return _inner.entries;
  }

  @override
  V? operator [](Object? key) => _inner[key];

  @override
  void operator []=(K key, V value) => _inner[key] = value;

  @override
  void clear() => _inner.clear();

  @override
  Iterable<K> get keys => _inner.keys;

  @override
  V? remove(Object? key) => _inner.remove(key);
}
