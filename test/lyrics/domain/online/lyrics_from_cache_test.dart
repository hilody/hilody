import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:hilody/src/lyrics/domain/online/online_rows.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/text/domain/line_reading.dart';

final _now = DateTime.utc(2026, 11, 23, 12);

LyricsSource _source(String id) => LyricsSource(
  id: id,
  name: id,
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: true,
);

OnlineText _text(String words, {required bool synced}) =>
    OnlineText([LyricLine(Duration.zero, words)], synced: synced);

OnlineCacheEntry _row(
  String id, {
  OnlineText? text,
  bool instrumental = false,
  int? durationMs,
}) => OnlineCacheEntry(
  providerId: id,
  fetchedAt: _now,
  found: true,
  remoteId: 'r-$id',
  text: text,
  instrumental: instrumental,
  remoteDurationMs: durationMs,
);

String? _from(
  List<OnlineCacheEntry> cache, {
  List<String> order = const ['a', 'b', 'c'],
  RejectedResults rejected = const RejectedResults(),
}) => switch (lyricsFromCache(
  cache,
  [for (final id in order) _source(id)],
  const Duration(seconds: 200),
  rejected,
)) {
  LyricsShown(:final lyrics) =>
    '${lyrics.online!.providerId}:${lyrics.synced ? 'synced' : 'plain'}',
  LyricsInstrumental(:final ref) => '${ref.providerId}:instrumental',
  _ => null,
};

void main() {
  final plain = _text('p', synced: false);
  final synced = _text('s', synced: true);

  test('synced beats plain whatever the order of the sources', () {
    expect(
      _from([_row('a', text: plain), _row('b', text: synced)]),
      'b:synced',
    );
  });

  test('among synced ones the first in list order wins, then plain ones', () {
    expect(
      _from([_row('c', text: synced), _row('b', text: synced)]),
      'b:synced',
    );
    expect(_from([_row('c', text: plain), _row('b', text: plain)]), 'b:plain');
  });

  test('any text beats the instrumental flag, even above it', () {
    expect(
      _from([_row('a', instrumental: true), _row('c', text: plain)]),
      'c:plain',
    );
    expect(
      _from([_row('a', instrumental: true), _row('b', instrumental: true)]),
      'a:instrumental',
    );
  });

  test(
    'an instrumental first in the list is the result when nothing has text',
    () {
      expect(_from([_row('b', instrumental: true)]), 'b:instrumental');
    },
  );

  test('synced is what the parsed text says, not the column it came from', () {
    // The same source stores its text in either column: only the parse counts.
    expect(
      _from([
        _row('a', text: _text('x', synced: false)),
        _row('b', text: synced),
      ]),
      'b:synced',
    );
  });

  test('a refused synced result or one of another length is ignored', () {
    final refused = RejectedResults(hashes: {lyricsContentHash(synced.lines)});
    expect(
      _from([
        _row('a', text: plain),
        _row('b', text: synced),
      ], rejected: refused),
      'a:plain',
    );
    expect(
      _from([
        _row('a', text: plain),
        _row('b', text: synced, durationMs: 260000),
      ]),
      'a:plain',
    );
  });

  test('a source that is not in the list is ignored', () {
    expect(_from([_row('z', text: synced)]), isNull);
  });

  OnlineText worded({LyricsReading? reading}) => OnlineText(
    const [
      LyricLine(
        Duration.zero,
        'w',
        words: [LyricWord(Duration.zero, Duration(seconds: 1), 0, 1)],
      ),
    ],
    synced: true,
    reading: reading,
  );

  test('word times of this recording win over a line-timed result above', () {
    List<OnlineCacheEntry> cache(int? ms) => [
      _row('a', text: synced, durationMs: 200000),
      _row('b', text: worded(), durationMs: ms),
    ];
    expect(_from(cache(200400)), 'b:synced');
    expect(_from(cache(202000)), 'a:synced');
    expect(_from(cache(201000)), 'a:synced');
    expect(_from(cache(null)), 'a:synced');
  });

  test('word times never drop the plugin reading of the chosen result', () {
    final reading = LyricsReading(
      source: const PluginReadingSource(
        installId: 'a',
        pluginName: 'a',
        pluginVersion: '1',
      ),
      language: 'ja-Latn',
      byText: const {'s': LineReading(text: 'x')},
    );
    final read = OnlineText(synced.lines, synced: true, reading: reading);
    expect(
      _from([
        _row('a', text: read),
        _row('b', text: worded(), durationMs: 200000),
      ]),
      'a:synced',
    );
    expect(
      _from([
        _row('a', text: read),
        _row('b', text: worded(reading: reading), durationMs: 200000),
      ]),
      'b:synced',
    );
  });
}
