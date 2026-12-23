import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/song_lookup/song_candidate.dart';
import 'package:hilody/src/library/domain/song_lookup/song_match.dart';

SongCandidate song(
  String title,
  List<String> artists, {
  int? seconds = 200,
  String version = '',
  List<String> albums = const [],
  String id = 'a',
}) => SongCandidate(
  id: id,
  title: title,
  artists: artists,
  durationMs: seconds == null ? null : seconds * 1000,
  version: version,
  releases: [for (final a in albums) SongRelease(album: a)],
);

SongMatch judge(
  String title,
  String artist,
  SongCandidate c, {
  List<String> albums = const [],
  int? seconds = 200,
}) => rankSongMatches(
  query: SongQuery(title: title, artist: artist),
  candidates: [c],
  albums: albums,
  durationMs: seconds == null ? null : seconds * 1000,
).single;

bool tick(
  String title,
  String artist,
  SongCandidate c, {
  String? songTitle,
  List<String>? songArtists,
}) => mayPreTick(
  judge(title, artist, c),
  query: SongQuery(title: title, artist: artist),
  songTitles: [songTitle ?? title],
  songArtists: songArtists ?? [artist],
);

const match = SongMatchLevel.match;
const possible = SongMatchLevel.possible;
const other = SongMatchLevel.other;

void main() {
  final yesterday = song('Yesterday', ['The Beatles'], albums: ['Help!']);

  test('case, punctuation, width, accents and "feat." do not count', () {
    expect(judge('  yesterday! ', 'the beatles', yesterday).level, match);
    expect(judge('Ｙｅｓｔｅｒｄａｙ', 'The Beatles', yesterday).level, match);
    final c = song('Bùa Yêu', ['Bích Phương']);
    expect(judge('Bùa Yêu (feat. X)', 'Bich Phuong', c).level, match);
    expect(judge('Bua yeu ft. X', 'Bích Phương', c).level, match);
    final punctuation = song('!!!', ['A']);
    expect(judge('???', 'A', punctuation).level, other);
  });

  test('kana voicing marks count', () {
    expect(judge('ガ', 'A', song('カ', ['A'])).level, other);
  });

  test('title and artist have to fit', () {
    final m = judge('Help', 'The Beatles', yesterday);
    expect(m.level, other);
    expect(m.reasons, [SongMatchReason.otherTitle]);
    expect(judge('Yesterday', 'Oasis', yesterday).reasons, [
      SongMatchReason.otherArtist,
    ]);
  });

  test('the whole artist text or its first name, split at , & x', () {
    final c = song('Trốn Tìm', ['Đen']);
    expect(judge('Trốn Tìm', 'Đen, Mỹ Tâm', c).level, match);
    expect(judge('Trốn Tìm', 'Đen & Mỹ Tâm', c).level, match);
    expect(judge('Trốn Tìm', 'Đen x Mỹ Tâm', c).level, match);
    expect(judge('Trốn Tìm', 'Đen × Mỹ Tâm', c).level, match);
    expect(judge('Trốn Tìm', 'Mỹ Tâm, Đen', c).level, other);
    final both = song('Trốn Tìm', ['Đen & Mỹ Tâm']);
    expect(judge('Trốn Tìm', 'Mỹ Tâm', both).level, match);
    // The default rules split at "/", the whole text still fits.
    final kda = song('POP/STARS', ['K/DA']);
    expect(judge('POP/STARS', 'K/DA', kda).level, match);
  });

  test('up to 3 seconds apart', () {
    expect(
      judge('Yesterday', 'The Beatles', yesterday, seconds: 203).level,
      match,
    );
    final m = judge('Yesterday', 'The Beatles', yesterday, seconds: 204);
    expect((m.level, m.offSeconds), (possible, 4));
    expect(m.reasons, [SongMatchReason.durationOff]);
  });

  test('an unknown length is never a match', () {
    final m = judge('Yesterday', 'The Beatles', yesterday, seconds: null);
    expect(m.level, possible);
    expect(m.reasons, [SongMatchReason.durationUnknown]);
    final c = song('Yesterday', ['The Beatles'], seconds: null);
    expect(judge('Yesterday', 'The Beatles', c).level, possible);
  });

  test("the song's albums have to be among the releases", () {
    SongMatch on(List<String> albums) =>
        judge('Yesterday', 'The Beatles', yesterday, albums: albums);
    expect(on(['help']).level, match);
    expect(on(['', ' ']).level, match);
    expect(on(['Love Songs']).reasons, [SongMatchReason.otherAlbum]);
    expect(on(['Help!', 'Love Songs']).level, possible);
  });

  test('a note from the source means another take', () {
    SongMatch noted(String version, {String title = 'Yesterday'}) => judge(
      title,
      'The Beatles',
      song(title, ['The Beatles'], version: version),
    );
    for (final v in ['explicit', 'Clean', 'album version', '']) {
      expect(noted(v).level, match, reason: v);
    }
    expect(noted('Korean version').reasons, [SongMatchReason.otherVersion]);
    expect(noted('live').level, possible);
    expect(noted('live', title: 'Yesterday (Live)').level, match);
    expect(noted('live', title: 'Alive').level, possible);
  });

  test('a take word on every album name', () {
    SongMatch on(List<String> albums, {List<String> own = const []}) => judge(
      'Yesterday',
      'The Beatles',
      song('Yesterday', ['The Beatles'], albums: albums),
      albums: own,
    );
    expect(on(['Hits (Karaoke Version)']).reasons, [
      SongMatchReason.otherVersion,
    ]);
    for (final word in [
      'Live',
      'Instrumental',
      'Remix',
      'Acoustic',
      'Demo',
      'Cover',
    ]) {
      expect(on(['The $word One']).level, possible, reason: word);
    }
    for (final album in ['Alive', 'Recovery', 'Lives', 'Demons']) {
      expect(on([album]).level, match, reason: album);
    }
    expect(on(['Live at X', 'Help!']).level, match);
    expect(on(['Live at X'], own: ['Live at X']).level, match);
    expect(on(['Live at X', 'Karaoke'], own: ['Live at X']).level, possible);
  });

  test('without an artist: possible at best, and only by length', () {
    for (final blank in ['', 'Unknown', 'unknown artist']) {
      final m = judge('Yesterday', blank, yesterday);
      expect(m.level, possible);
      expect(m.reasons, [SongMatchReason.noArtist]);
    }
    expect(judge('Yesterday', '', yesterday, seconds: 250).level, other);
    expect(judge('Yesterday', '', yesterday, seconds: null).level, other);
  });

  test('order: level, exact accents, closer length, plugin order', () {
    final ranked = rankSongMatches(
      query: const SongQuery(title: 'Vì Anh', artist: 'A'),
      durationMs: 200000,
      candidates: [
        song('Else', ['A'], id: 'other'),
        song('Vì Anh', ['A'], id: 'far', seconds: 300),
        song('Vị Anh', ['A'], id: 'accent'),
        song('Vì Anh', ['A'], id: 'two', seconds: 202),
        song('Vì Anh', ['A'], id: 'first', seconds: 201),
        song('Vì Anh', ['A'], id: 'second', seconds: 201),
      ],
    );
    expect(ranked.map((m) => m.candidate.id), [
      'first',
      'second',
      'two',
      'accent',
      'far',
      'other',
    ]);
  });

  test('a same-titled song of someone else is not a match', () {
    final c = song('Ngày Hôm Qua', ['Vũ Cát Tường'], seconds: 247);
    final m = judge('Ngày Hôm Qua', 'Quái Vật Tí Hon', c, seconds: 246);
    expect(m.level, other);
  });

  test('ticked in advance only for an exact match', () {
    expect(tick('Yesterday', 'The Beatles', yesterday), isTrue);
    // Not a match.
    final live = song('Yesterday', ['The Beatles'], version: 'live');
    expect(tick('Yesterday', 'The Beatles', live), isFalse);
    // Accents differ.
    final vi = song('Vị Anh', ['A']);
    expect(judge('Vì Anh', 'A', vi).level, match);
    expect(tick('Vì Anh', 'A', vi), isFalse);
    expect(
      tick('Yesterday', 'Beyonce', song('Yesterday', ['Beyoncé'])),
      isFalse,
    );
  });

  test('ticked in advance only with exactly the same artists', () {
    final duet = song('Song', ['A', 'B']);
    expect(tick('Song', 'A', duet), isFalse);
    expect(tick('Song', 'A, B', duet), isTrue);
    expect(tick('Song', 'B & A', duet), isTrue, reason: 'order does not count');
    expect(tick('Song', 'A, B', song('Song', ['A'])), isFalse);
    // The song's own artists decide, the searched one only without any.
    expect(tick('Song', 'A', song('Song', ['A']), songArtists: ['C']), isFalse);
    expect(tick('Song', 'A', song('Song', ['A']), songArtists: []), isTrue);
    expect(
      tick('Song', 'A', song('Song', ['A']), songArtists: ['Unknown Artist']),
      isTrue,
    );
  });

  test('a "feat." title is never ticked in advance', () {
    final c = song('Bùa Yêu', ['Bích Phương']);
    expect(tick('Bùa Yêu (feat. X)', 'Bích Phương', c), isFalse);
    expect(
      tick('Bùa Yêu', 'Bích Phương', c, songTitle: 'Bùa Yêu (feat. X)'),
      isFalse,
    );
  });

  test('"feat." written any way blocks the tick', () {
    final c = song('Bùa Yêu', ['Bích Phương']);
    for (final guest in [
      'feat X',
      'ft X',
      'FT. X',
      'featuring X',
      '(feat X)',
      '[ft X]',
      '（feat. X）',
      'ｆｅａｔ． X',
    ]) {
      expect(
        tick('Bùa Yêu', 'Bích Phương', c, songTitle: 'Bùa Yêu $guest'),
        isFalse,
        reason: guest,
      );
    }
    for (final word in ['Left', 'Feature', 'Defeat', 'Soft', 'Ft2']) {
      expect(tick(word, 'A', song(word, ['A'])), isTrue, reason: word);
    }
  });

  test('wide brackets around a guest do not change the title', () {
    expect(judge('夜（feat. B）', 'A', song('夜', ['A'])).level, match);
    expect(judge('夜', 'A', song('夜　（ft　B）', ['A'])).level, match);
    expect(judge('夜 (  ft B)', 'A', song('夜', ['A'])).level, match);
  });

  test('the whole artist text counts, both ways', () {
    for (final (mine, theirs) in [
      ('Tyler, The Creator', 'Tyler The Creator'),
      ('Tyler The Creator', 'Tyler, The Creator'),
    ]) {
      final c = song('Song', [theirs]);
      expect(judge('Song', mine, c).level, match, reason: mine);
    }
  });

  test('every artist the song holds has to fit', () {
    final c = song('Song', ['A']);
    expect(tick('Song', 'A', c, songArtists: ['A', 'C']), isFalse);
    expect(tick('Song', 'A', c, songArtists: ['C', 'A']), isFalse);
  });

  test('a run of spaces does not stall the split', () {
    final watch = Stopwatch()..start();
    splitForCompare('a${' ' * 30000}b', null);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('a long tag does not stall the ranking', () {
    final albums = [for (var j = 0; j < 50; j++) '$j'];
    final candidates = [
      for (var i = 0; i < 10; i++)
        song('Song', ['A'], id: '$i', albums: albums),
    ];
    for (final long in [
      'a${' ' * 1022}b',
      '(feat ' * 170,
      'Tuyển tập những bài hát ' * 42,
    ]) {
      final watch = Stopwatch()..start();
      rankSongMatches(
        query: SongQuery(title: long, artist: long),
        candidates: candidates,
        albums: [long],
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    }
  });
}
