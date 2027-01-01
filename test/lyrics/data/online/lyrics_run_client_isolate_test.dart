import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/lyrics_parse_jobs.dart';
import 'package:hilody/src/lyrics/data/online/lyrics_run_client.dart';
import 'package:hilody/src/lyrics/data/online/source_run.dart';
import 'package:hilody/src/lyrics/domain/online/candidate_reader.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../support/fake_plugin_runner.dart';

const _id = 'p1';

/// The real runner holds futures, ports and queues; none of that may reach
/// the isolate with the answer text.
class _HeavyRunner extends FakePluginRunner {
  // ignore: unreachable_from_main
  final pending = Completer<void>().future;
}

/// Answers above the isolate threshold, read on a real isolate (the default
/// runner): nothing but the answer text may travel to it.
void main() {
  late _HeavyRunner runner;
  late LyricsRunClient client;
  setUp(() {
    runner = _HeavyRunner();
    client = LyricsRunClient(runner);
  });

  final longLine = 'la ' * 40;
  String bigLrc() => [
    for (var i = 0; i < 400; i++)
      '[${(i ~/ 60).toString().padLeft(2, '0')}:'
          '${(i % 60).toString().padLeft(2, '0')}.00] $longLine',
  ].join('\n');

  test('a large search answer is read on a real isolate', () async {
    final lrc = bigLrc();
    expect(lrc.length, greaterThan(lyricsIsolateThreshold));
    runner.answer(
      _id,
      'lyrics.search',
      searchAnswer([searchItem(lyrics: lrc)]),
    );
    final run = await client.searchByTags(
      _id,
      title: 'Song',
      artist: 'Artist',
      artists: const ['Artist'],
      album: null,
      duration: const Duration(seconds: 200),
    );
    expect(run, isA<SourceOk<SearchRead>>());
    expect((run as SourceOk<SearchRead>).value.candidates, hasLength(1));
  });

  test('a large lyrics answer is read on a real isolate', () async {
    final lrc = bigLrc();
    runner.answer(
      _id,
      'lyrics.get',
      RunOk(jsonEncode({'data': lrc, 'type': 'lrc'})),
    );
    final run = await client.fetchLyrics(_id, '7');
    expect(run, isA<SourceOk<Object?>>());
    expect((run as SourceOk).value, isNotNull);
  });
}
