import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/reading/ruby_json_codec.dart';
import 'package:hilody/src/lyrics/data/translation/romanize_script.dart';
import 'package:hilody/src/lyrics/data/translation/translate_runner.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_failure.dart';
import 'package:hilody/src/plugins/data/run/plugin_pauses.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';

import '../../support/fake_plugin_runner.dart';

const _id = 'plugin-a';

void main() {
  late FakePluginRunner fake;
  late PluginPauses pauses;
  late TranslateRunner runner;

  setUp(() {
    fake = FakePluginRunner();
    pauses = PluginPauses();
    runner = TranslateRunner(fake, pauses, script: const RomanizeScript());
  });
  tearDown(() => pauses.dispose());

  Future<ChunkResult> run(List<String> lines) => runner.runChunk(
    installId: _id,
    lines: lines,
    to: 'ja',
    timeout: const Duration(seconds: 90),
    allLines: lines,
  );

  test('is a romanize run of ai-translate only, input logging off', () async {
    fake.answer(_id, 'romanize.lines', const RunOk('[{"text":"yoru"}]'));
    await run(['夜']);
    final request = fake.calls.single;
    expect(request.script, 'romanize.lines');
    expect(request.kinds, {PluginKind.aiTranslate});
    expect(request.logInput, isFalse);
    expect((request.input! as Map)['from'], 'ja');
  });

  test('texts hold each reading as JSON, blank for an unusable line', () async {
    fake.answer(
      _id,
      'romanize.lines',
      RunOk(
        jsonEncode([
          {
            'text': 'yoru',
            'segments': [
              {'text': '夜', 'ruby': 'よる'},
            ],
          },
          {'text': ''},
        ]),
      ),
    );
    final chunk = ((await run(['夜', '空'])) as ChunkDone).chunk;
    final reading = decodeLineReading('夜', chunk.texts['夜']!)!;
    expect(reading.text, 'yoru');
    expect(reading.ruby, const [RubySpan(start: 0, end: 1, text: 'よる')]);
    expect(chunk.texts['空'], '');
    expect(decodeLineReading('空', ''), isNull);
    expect(decodeLineReading('夜', 'not json'), isNull);
    expect(chunk.detected, isEmpty);
  });

  test('a refused answer is logged as romanize', () async {
    fake.answer(_id, 'romanize.lines', const RunOk('{}'));
    expect(await run(['夜']), isA<ChunkFailed>());
    expect(fake.rejectedOutputs.single, (
      _id,
      'romanize.lines',
      'not an array',
    ));
  });

  test('a rate limit behind an all-unusable answer is that failure', () async {
    fake.answer(
      _id,
      'romanize.lines',
      const RunOk('[{}]', rateLimitSeen: Duration(seconds: 5)),
    );
    final result = await run(['夜']) as ChunkFailed;
    expect(result.failure, isA<RateLimited>());
  });
}
