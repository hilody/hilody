import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/lyrics.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:kanaru/src/lyrics/domain/online/online_text.dart';

void main() {
  test('same words, other timestamps and gaps: same hash', () {
    final a = [
      const LyricLine(Duration(seconds: 1), 'one'),
      const LyricLine(Duration(seconds: 2), ''),
      const LyricLine(Duration(seconds: 3), 'two'),
    ];
    final b = [
      const LyricLine(Duration(seconds: 9), 'one'),
      const LyricLine(Duration(seconds: 12), 'two'),
    ];
    expect(lyricsContentHash(a), lyricsContentHash(b));
    expect(lyricsContentHash(a), matches(RegExp(r'^[0-9a-f]{64}$')));
  });

  test('any text change changes the hash', () {
    const a = [
      LyricLine(Duration.zero, 'one'),
      LyricLine(Duration.zero, 'two'),
    ];
    const b = [
      LyricLine(Duration.zero, 'one'),
      LyricLine(Duration.zero, 'twp'),
    ];
    const c = [
      LyricLine(Duration.zero, 'two'),
      LyricLine(Duration.zero, 'one'),
    ];
    expect(lyricsContentHash(a), isNot(lyricsContentHash(b)));
    expect(lyricsContentHash(a), isNot(lyricsContentHash(c)));
  });

  test('pins the stored hash values', () {
    expect(
      lyricsContentHash(const []),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
    expect(
      lyricsContentHash(const [LyricLine(Duration.zero, 'Shape of You')]),
      'e59ae6d46a11059ae5dff0ad466127504aa0322934018853479e67c5f5a5d8ef',
    );
    expect(
      lyricsContentHash(const [
        LyricLine(Duration.zero, 'Shape of You'),
        LyricLine(Duration.zero, '   '),
        LyricLine(Duration.zero, 'D\u00e9j\u00e0 vu'),
      ]),
      'bceef56842e41c15a2152fc9ce0998406565bdb601644d922bb7ca5a6e29feab',
    );
  });

  test('the online candidate hash is the same stored value', () {
    const candidate = LyricsCandidate(
      providerId: 'p',
      remoteId: '1',
      title: 'Shape of You',
      artist: 'Ed Sheeran',
      body: LyricsBody(plain: 'Shape of You'),
    );
    expect(
      candidateContentHash(candidate),
      'e59ae6d46a11059ae5dff0ad466127504aa0322934018853479e67c5f5a5d8ef',
    );
  });
}
