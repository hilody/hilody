import 'package:drift/drift.dart' show Constant;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/lyrics/data/reading/cached_romanizer.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/reading_segment.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';

import '../../../database/support/test_db.dart';

const ja = ReadingLang.ja;
const ko = ReadingLang.ko;

/// Reads each text as [sound], with ruby and a segment over its first letter.
class _Engine implements Romanizer {
  String sound = 'one';
  bool usesDictionary = true;
  Object? error;
  CancelToken? cancelDuringRead;
  int calls = 0;

  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async {
    calls++;
    if (error case final e?) throw e;
    cancelDuringRead?.cancel();
    return ReadingBatch(
      lines: {
        for (final t in texts)
          t: LineReading(
            ruby: const [RubySpan(start: 0, end: 1, text: 'そら')],
            text: sound,
            segments: const [
              ReadingSegment(srcStart: 0, srcEnd: 1, readStart: 0, readEnd: 1),
            ],
          ),
      },
      usedDictionary: usesDictionary,
    );
  }
}

void main() {
  late AppDatabase db;
  late _Engine engine;
  String engineVersion = '1';
  String? dict = 'aaaaaaaa';

  setUp(() {
    db = openTestDb();
    engine = _Engine();
    engineVersion = '1';
    dict = 'aaaaaaaa';
  });
  tearDown(() => db.close());

  Future<ReadingBatch> read({
    ReadingLang lang = ja,
    String text = '空',
    CancelToken? cancel,
  }) => CachedRomanizer(
    engine: engine,
    db: db,
    engineVersion: engineVersion,
    dictVersion: (_) => dict,
    now: () => 1,
  ).read([text], lang, cancel: cancel);

  Future<List<LyricsReadingRow>> rows() => db.select(db.lyricsReadings).get();

  test('a stored reading is returned whole without the engine', () async {
    final first = await read();
    engine.sound = 'two';
    final again = await read();
    expect(engine.calls, 1);
    expect(again.lines, first.lines);
    expect(again.usedDictionary, isTrue);
    final row = (await rows()).single;
    expect((row.source, row.language), ('engine', 'ja'));
    expect((row.engineVersion, row.dictVersion), ('1', 'aaaaaaaa'));
  });

  test('other text or language is its own row', () async {
    await read();
    await read(text: '海');
    await read(lang: ReadingLang.zh);
    expect(engine.calls, 3);
    expect(await rows(), hasLength(3));
  });

  test('a newline inside a text is not two texts', () async {
    Future<ReadingBatch> of(List<String> texts) => CachedRomanizer(
      engine: engine,
      db: db,
      engineVersion: '1',
      dictVersion: (_) => 'aaaaaaaa',
      now: () => 1,
    ).read(texts, ja);
    await of(['空\n海']);
    expect((await of(['空', '海'])).lines.keys, ['空', '海']);
    expect(engine.calls, 2);
  });

  for (final change in ['engine', 'dictionary']) {
    test('a new $change version reads again', () async {
      await read();
      engine.sound = 'two';
      if (change == 'engine') engineVersion = '2';
      if (change == 'dictionary') dict = 'bbbbbbbb';
      expect((await read()).lines['空']!.text, 'two');
      expect((await read()).lines['空']!.text, 'two');
      expect(engine.calls, 2);
    });
  }

  test('without its dictionary the stored reading stays', () async {
    await read();
    dict = null;
    engineVersion = '2';
    engine
      ..sound = 'kana only'
      ..usesDictionary = false;
    expect((await read()).lines['空']!.text, 'one');
    expect(engine.calls, 1);
  });

  test('a dictionary that fails mid way keeps the stored reading', () async {
    await read();
    engineVersion = '2';
    engine
      ..sound = 'kana only'
      ..usesDictionary = false;
    expect((await read()).lines['空']!.text, 'one');
    expect((await rows()).single.engineVersion, '1');
  });

  test('a failed read keeps the stored one, or fails without one', () async {
    await read();
    engineVersion = '2';
    engine.error = StateError('native');
    expect((await read()).lines['空']!.text, 'one');
    await expectLater(read(text: '海'), throwsStateError);
    expect(await rows(), hasLength(1));
  });

  for (final lang in [ja, ReadingLang.zh]) {
    test('${lang.name} read without a dictionary is not stored', () async {
      dict = null;
      engine.usesDictionary = false;
      expect((await read(lang: lang)).lines['空']!.text, 'one');
      expect(await rows(), isEmpty);
    });

    test(
      '${lang.name} without its dictionary keeps the stored reading',
      () async {
        await read(lang: lang);
        dict = null;
        engineVersion = '2';
        expect((await read(lang: lang)).lines['空']!.text, 'one');
        expect(engine.calls, 1);
      },
    );
  }

  test('Korean is stored although it uses no dictionary', () async {
    engine.usesDictionary = false;
    await read(lang: ko, text: '별');
    await read(lang: ko, text: '별');
    expect(engine.calls, 1);
    expect((await rows()).single.dictVersion, isNull);
  });

  test('a cancelled batch is not stored', () async {
    final token = CancelToken();
    engine.cancelDuringRead = token;
    await read(cancel: token);
    expect(await rows(), isEmpty);
  });

  for (final (name, json) in [
    ('not JSON', '{'),
    ('empty', '{}'),
    ('a broken line', '{"空":{"text":"old"},"x":1}'),
    ('broken ruby', '{"空":{"text":"old","ruby":[{"start":"0"}]}}'),
    (
      'ruby out of range',
      '{"空":{"text":"old","ruby":[{"start":5,"end":6,"text":"a"}]}}',
    ),
  ]) {
    test('a row with $name is read again', () async {
      await read();
      await db
          .update(db.lyricsReadings)
          .write(LyricsReadingsCompanion.custom(linesJson: Constant(json)));
      engine.sound = 'two';
      expect((await read()).lines['空']!.text, 'two');
      expect(engine.calls, 2);
    });
  }
}
