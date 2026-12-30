import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/song_lookup/song_rows.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_match.dart';
import 'package:hilody/src/lyrics/domain/online/picker_order.dart';

const _main = SongRowGroup.main;
const _version = SongRowGroup.otherVersion;
const _other = SongRowGroup.other;

LyricsMatch _match(
  String title,
  String artist, {
  int? delta,
  bool rejected = false,
}) => LyricsMatch(
  candidate: LyricsCandidate(
    providerId: 'p',
    remoteId: title,
    title: title,
    artist: artist,
  ),
  score: 0,
  delta: delta == null ? null : Duration(seconds: delta),
  goodMatch: false,
  metadataGood: false,
  rejected: rejected,
);

const _lyrics = LyricsBody(plain: 'a');
const _synced = LyricsBody(syncedLrc: '[00:01.00]a');
const _karaoke = LyricsBody(syncedLrc: '[00:01.00]a', wordTimed: true);
const _wordless = LyricsBody(instrumental: true);

PickerRow _row(
  String id, {
  SongRowGroup group = _main,
  bool rejected = false,
  LyricsBody? body = _synced,
  int? delta = 0,
  int source = 0,
  int position = 0,
}) => PickerRow(
  ref: (providerId: 'p$source', remoteId: id),
  group: group,
  rejected: rejected,
  body: body,
  delta: delta == null ? null : Duration(seconds: delta),
  source: source,
  position: position,
);

List<String> _ids(List<PickerRow> rows) => [
  for (final r in rows) r.ref.remoteId,
];

void main() {
  // (text, song artist, result title, result artist, delta, group)
  const cases = [
    ('Hello Adele', 'Adele', 'Hello', 'Adele', 1, _main),
    ('Hello Adele', 'Adele', 'Hello', 'Adele', 8, _version),
    ('Hello Adele', 'Adele', 'Hello (Live)', 'Adele', 0, _version),
    ('Hello Adele', 'Adele', 'Hello', 'Lionel Richie', 0, _other),
    ('Hello', null, 'Hello', 'Lionel Richie', null, _main),
    ('Song A B', 'A; B', 'Song', 'A', 0, _main),
    ('Hello Adele', 'Track 01', 'Hello', 'Adele', 0, _main),
    (
      'Iron Maiden Iron Maiden',
      'Iron Maiden',
      'Iron Maiden',
      'Iron Maiden',
      0,
      _main,
    ),
    ('Love Story Taylor Swift', 'Love', 'Love Story', 'Taylor Swift', 0, _main),
    ('A Song', 'A', 'A Song', 'A', 0, _main),
    ('A Song A', 'A', 'A Song', 'A', 0, _main),
    ('Queen of Hearts', 'Queen', 'Queen of Hearts', 'Queen', 0, _main),
    ('Queen of Hearts Queen', 'Queen', 'Queen of Hearts', 'Queen', 0, _main),
    ('Hello Adele', 'Adele', 'Adele - Hello', 'Adele', 0, _main),
    ('Hello Adele', 'Adele', 'Hello ft. X', 'Adele', 0, _main),
    ('Hello (Live) Adele', 'Adele', 'Hello', 'Adele', 0, _version),
    ('Hello - Live Adele', 'Adele', 'Hello', 'Adele', 0, _version),
    ('Hello Adele', 'Adele', 'Hello - Live', 'Adele', 0, _version),
    ('Rock & Roll (Live)', null, 'Rock & Roll', 'Led', 0, _version),
    ('Rock & Roll', null, 'Rock & Roll (Live)', 'Led', 0, _version),
    (
      'Blinding Lights The Weeknd',
      'The Weeknd',
      'Blinding Lights',
      'The Weeknd',
      0,
      _main,
    ),
    ('Hello Adele', 'Adele', 'Skyfall', 'Adele', 0, _other),
    // A note on one side only is another take, however alike the titles.
    (
      'Everything I Do I Do It for You Bryan Adams',
      'Bryan Adams',
      'Everything I Do I Do It for You (Live)',
      'Bryan Adams',
      0,
      _version,
    ),
    (
      'Everything I Do I Do It for You (Live) Bryan Adams',
      'Bryan Adams',
      'Everything I Do I Do It for You',
      'Bryan Adams',
      0,
      _version,
    ),
    ('Hello Adele', 'Adele', 'Adele - Hello - Live', 'Adele', 0, _version),
    // Featuring and release notes, and the artist around a dash, are no take.
    (
      'Everything I Do I Do It for You Bryan Adams',
      'Bryan Adams',
      'Everything I Do I Do It for You (feat. X)',
      'Bryan Adams',
      0,
      _main,
    ),
    ('Hello Adele', 'Adele', 'Hello - 2011 Remaster', 'Adele', 0, _main),
    ('Hello Adele', 'Adele', 'Hello (Adele)', 'Adele', 0, _main),
    ('Adele - Hello', 'Adele', 'Hello', 'Adele', 0, _main),
    ('Hello - Adele', 'Adele', 'Hello', 'Adele', 0, _main),
    ('Palette IU (아이유)', 'IU (아이유)', 'Palette', 'IU', 0, _main),
    ('Dynamite BTS', 'BTS', 'Dynamite', 'BTS (방탄소년단)', 0, _main),
    ('恋愛 千石撫子 (CV:花澤香菜)', '千石撫子 (CV:花澤香菜)', '恋愛', '千石撫子', 0, _main),
  ];

  for (final (text, song, title, artist, delta, group) in cases) {
    test('"$text" (song by $song): $title / $artist is ${group.name}', () {
      expect(
        pickerGroupOf(
          text,
          _match(title, artist, delta: delta),
          artist: song,
          artists: song == null ? const [] : song.split('; '),
        ),
        group,
      );
    });
  }

  test('a rejected result is under "other"', () {
    expect(
      pickerGroupOf('Hello', _match('Hello', 'Adele', rejected: true)),
      _other,
    );
  });

  test('order: group, rejected, kind, difference, source, position', () {
    final rows = [
      _row('other', group: _other, body: _karaoke),
      _row('version', group: _version, body: _karaoke),
      _row('unknown', body: null),
      _row('wordless', body: _wordless),
      _row('plain', body: _lyrics),
      _row('later source', source: 1),
      _row('second', position: 1),
      _row('first'),
      _row('no length', delta: null),
      _row('further', delta: 2),
      _row('karaoke', body: _karaoke, delta: 3),
      _row('refused', group: _other, rejected: true),
      _row('other plain', group: _other, body: _lyrics),
    ];
    expect(_ids(mergePickerRows(const [], rows, resort: true)), [
      'karaoke',
      'first',
      'second',
      'later source',
      'further',
      'no length',
      'plain',
      'wordless',
      'unknown',
      'version',
      'other',
      'other plain',
      'refused',
    ]);
  });

  test('two sources with one song give two rows', () {
    final rows = mergePickerRows(
      [_row('same')],
      [_row('same', source: 1)],
      resort: true,
    );
    expect(rows.length, 2);
  });

  test('while it may still move, a better result goes up', () {
    final rows = mergePickerRows(
      [_row('old', delta: 2)],
      [_row('new', body: _karaoke)],
      resort: true,
    );
    expect(_ids(rows), ['new', 'old']);
    expect([for (final r in rows) r.more], [false, false]);
  });

  test('after that, what is shown stays and the rest follows', () {
    final rows = mergePickerRows(
      [_row('old', delta: 2), _row('older', group: _other)],
      [_row('b', delta: 1), _row('a', body: _karaoke)],
      resort: false,
    );
    expect(_ids(rows), ['old', 'older', 'a', 'b']);
    expect([for (final r in rows) r.more], [false, false, true, true]);
  });

  test('the first answer is not "more", however late', () {
    final rows = mergePickerRows(const [], [_row('a')], resort: false);
    expect(rows.single.more, isFalse);
  });
}
