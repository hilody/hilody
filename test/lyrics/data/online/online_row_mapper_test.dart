import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/data/online/online_row_mapper.dart';
import 'package:hilody/src/lyrics/data/online/pin_store.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/candidate_reader.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/online_resolution.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../../database/support/test_db.dart';

void main() {
  test('T2: plain lyrics hide word times on receipt and DB reload', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final cache = OnlineCacheStore(db);
    final body = readLyricsOutput(
      jsonEncode({
        'type': 'txt',
        'data': '朝',
        'romanized': {'data': '[00:01.00]<00:01.00>asa'},
      }),
      providerId: 'p1',
    )!;
    await cache.putFound(
      'k-word',
      'p1',
      remoteId: 'r1',
      plainText: body.plain,
      romanizedText: body.romanizedText,
      now: 1000,
      run: <R>(f) async => await f(),
    );
    final entry = await entryOfRow(
      (await cache.readFresh('k-word', now: 2000)).single,
      <R>(f) async => await f(),
    );
    expect(
      [
        body.reading?.readingForText('朝')?.text,
        entry.reading?.readingForText('朝')?.text,
      ],
      ['asa', 'asa'],
    );
  });

  test('stored rows resolve to online lyrics, kept before cached', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final track = TrackId(
      await addTrack(db, await addSource(db), locator: 'a'),
    );
    await PinStore(db).put(
      track,
      providerId: 'gone',
      providerName: 'Old',
      remoteId: 'r',
      syncedText: '[00:01.00] kept',
      now: 1,
    );
    final cache = OnlineCacheStore(db);
    await cache.putFound('k', 'p', remoteId: 'c', plainText: 'cached', now: 2);

    const sources = [
      LyricsSource(
        id: 'p',
        name: 'P',
        version: 1,
        origin: LyricsSourceOrigin.repo,
        enabled: true,
      ),
    ];
    final entries = [
      for (final r in await cache.readFresh('k', now: 3)) await entryOfRow(r),
    ];
    final pin = await pickOfRow((await PinStore(db).read(track))!);
    LyricsResolution resolve({bool withPin = true}) => resolveTrackLyrics(
      choice: null,
      pin: withPin ? pin : null,
      local: null,
      cache: entries,
      sources: sources,
      autoOn: true,
      autoSearchable: true,
      now: DateTime.fromMillisecondsSinceEpoch(3),
    );

    final kept = (resolve().state as LyricsShown).lyrics;
    expect(
      (kept.online!.providerName, kept.synced, kept.lines.single.text),
      ('Old', true, 'kept'),
    );
    final auto = (resolve(withPin: false).state as LyricsShown).lyrics;
    expect(
      (auto.online!.providerName, auto.synced, auto.lines.single.text),
      ('P', false, 'cached'),
    );
  });

  group('R3 mapper alignment and sanitization', () {
    test('type=txt with LRC-looking timestamp round-trips romanized through entryOfRow and pickOfRow', () async {
      final db = openTestDb();
      addTearDown(db.close);
      final track = TrackId(
        await addTrack(db, await addSource(db), locator: 'txt-stamp.flac'),
      );
      final cache = OnlineCacheStore(db);
      final pins = PinStore(db);

      final body = readLyricsOutput(
        jsonEncode({
          'type': 'txt',
          'data': '[00:01]朝',
          'romanized': {'language': 'ja-Latn', 'data': 'asa'},
        }),
        providerId: 'p1',
      )!;
      expect(body.syncedLrc, isNull);
      expect(body.plain, '[00:01]朝');
      expect(body.reading!.readingForText('朝')?.text, 'asa');

      await cache.putFound(
        'k-txt',
        'p1',
        remoteId: 'r1',
        plainText: body.plain,
        romanizedText: body.romanizedText,
        romanizedLanguage: body.romanizedLanguage,
        now: 1000,
        run: <R>(f) async => await f(),
      );
      await pins.put(
        track,
        providerId: 'p1',
        providerName: 'P1',
        remoteId: 'r1',
        plainText: body.plain,
        romanizedText: body.romanizedText,
        romanizedLanguage: body.romanizedLanguage,
        now: 1000,
        run: <R>(f) async => await f(),
      );

      final entry = await entryOfRow(
        (await cache.readFresh('k-txt', now: 2000)).single,
        <R>(f) async => await f(),
      );
      expect(entry.text!.synced, isFalse);
      expect(entry.reading!.readingForText('朝')?.text, 'asa');

      final pick = await pickOfRow(
        (await pins.read(track))!,
        <R>(f) async => await f(),
      );
      expect(pick.text!.synced, isFalse);
      expect(pick.reading!.readingForText('朝')?.text, 'asa');

      // Also verify plain alignment mode even when romanized has a different
      // timestamp-like prefix (would fail under synced timestamp alignment).
      final stampedRomBody = readLyricsOutput(
        jsonEncode({
          'type': 'txt',
          'data': '[00:01]朝',
          'romanized': {'language': 'ja-Latn', 'data': '[00:99]asa'},
        }),
        providerId: 'p1',
      )!;
      expect(stampedRomBody.reading!.readingForText('朝')?.text, 'asa');
      await cache.putFound(
        'k-txt2',
        'p1',
        remoteId: 'r2',
        plainText: stampedRomBody.plain,
        romanizedText: stampedRomBody.romanizedText,
        romanizedLanguage: stampedRomBody.romanizedLanguage,
        now: 1000,
        run: <R>(f) async => await f(),
      );
      final entry2 = await entryOfRow(
        (await cache.readFresh('k-txt2', now: 2000)).single,
        <R>(f) async => await f(),
      );
      expect(entry2.text!.synced, isFalse);
      expect(entry2.reading!.readingForText('朝')?.text, 'asa');
    });

    test('DB ruby with foreign key returns null reading in entryOfRow and pickOfRow', () async {
      final db = openTestDb();
      addTearDown(db.close);
      final track = TrackId(
        await addTrack(db, await addSource(db), locator: 'foreign.flac'),
      );
      final cache = OnlineCacheStore(db);
      final pins = PinStore(db);
      const foreignRuby = '{"B":{"ruby":[{"start":0,"end":1,"text":"b"}]}}';

      await cache.putFound(
        'k-foreign',
        'p1',
        remoteId: 'r1',
        plainText: 'A',
        rubyJson: foreignRuby,
        now: 1000,
        run: <R>(f) async => await f(),
      );
      await pins.put(
        track,
        providerId: 'p1',
        providerName: 'P1',
        remoteId: 'r1',
        plainText: 'A',
        rubyJson: foreignRuby,
        now: 1000,
        run: <R>(f) async => await f(),
      );

      final entry = await entryOfRow(
        (await cache.readFresh('k-foreign', now: 2000)).single,
        <R>(f) async => await f(),
      );
      expect(entry.text, isNotNull);
      expect(entry.reading, isNull);

      final pick = await pickOfRow(
        (await pins.read(track))!,
        <R>(f) async => await f(),
      );
      expect(pick.text, isNotNull);
      expect(pick.reading, isNull);
    });

    test(
      'S3: entryOfRow and pickOfRow drop unsafe keys and empty readings',
      () async {
        final db = openTestDb();
        addTearDown(db.close);
        final track = TrackId(
          await addTrack(db, await addSource(db), locator: 'bidi.flac'),
        );
        final cache = OnlineCacheStore(db);
        final pins = PinStore(db);

        for (final (label, rubyJson, romText) in <(String, String?, String?)>[
          (
            'RLM key must not be reassigned to A',
            '{"A\u200F":{"ruby":[{"start":0,"end":1,"text":"b"}]}}',
            null,
          ),
          (
            'ruby span text is only U+202E',
            '{"A":{"ruby":[{"start":0,"end":1,"text":"\u202E"}]}}',
            null,
          ),
          (
            'ruby key is only U+202E',
            '{"\u202E":{"ruby":[{"start":0,"end":1,"text":"b"}]}}',
            null,
          ),
          ('romanized_text is only U+202E', null, '\u202E'),
        ]) {
          final lyrics = romText == null ? 'A\u200F\nA' : 'A';
          await cache.putFound(
            'k-bidi-$label',
            'p1',
            remoteId: 'r1',
            plainText: lyrics,
            romanizedText: romText,
            rubyJson: rubyJson,
            now: 1000,
            run: <R>(f) async => await f(),
          );
          await pins.put(
            track,
            providerId: 'p1',
            providerName: 'P1',
            remoteId: 'r1',
            plainText: lyrics,
            romanizedText: romText,
            rubyJson: rubyJson,
            now: 1000,
            run: <R>(f) async => await f(),
          );

          final entry = await entryOfRow(
            (await cache.readFresh('k-bidi-$label', now: 2000)).single,
            <R>(f) async => await f(),
          );
          expect(entry.reading, isNull, reason: 'entryOfRow: $label');

          final pick = await pickOfRow(
            (await pins.read(track))!,
            <R>(f) async => await f(),
          );
          expect(pick.reading, isNull, reason: 'pickOfRow: $label');
        }

        // Mixed bidi inside otherwise valid DB reading is stripped cleanly.
        const mixedRuby =
            '{"朝":{"ruby":[{"start":0,"end":1,"text":"あ\u202Eさ"}]}}';
        await cache.putFound(
          'k-bidi-mixed',
          'p1',
          remoteId: 'r1',
          plainText: '朝',
          romanizedText: 'a\u202Esa',
          rubyJson: mixedRuby,
          now: 1000,
          run: <R>(f) async => await f(),
        );
        await pins.put(
          track,
          providerId: 'p1',
          providerName: 'P1',
          remoteId: 'r1',
          plainText: '朝',
          romanizedText: 'a\u202Esa',
          rubyJson: mixedRuby,
          now: 1000,
          run: <R>(f) async => await f(),
        );

        final entry = await entryOfRow(
          (await cache.readFresh('k-bidi-mixed', now: 2000)).single,
          <R>(f) async => await f(),
        );
        expect(entry.reading!.readingForText('朝')?.text, 'asa');
        expect(entry.reading!.readingForText('朝')?.ruby.single.text, 'あさ');

        final pick = await pickOfRow(
          (await pins.read(track))!,
          <R>(f) async => await f(),
        );
        expect(pick.reading!.readingForText('朝')?.text, 'asa');
        expect(pick.reading!.readingForText('朝')?.ruby.single.text, 'あさ');
      },
    );
  });
}
