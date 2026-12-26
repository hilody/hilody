import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyric_speaker.dart';

void main() {
  test('one artist is the name, a comma in it included', () {
    expect(
      lyricSpeaker(title: 'EARFQUAKE', artists: ['Tyler, The Creator']),
      'Tyler, The Creator',
    );
    expect(
      lyricSpeaker(title: 'Blinding Lights', artist: 'The Weeknd'),
      'The Weeknd',
    );
  });

  test('several artists, or none, give the title', () {
    expect(
      lyricSpeaker(
        title: 'Sunflower (Remix)',
        artists: ['Post Malone', 'Swae Lee'],
      ),
      'Sunflower',
    );
    expect(
      lyricSpeaker(title: 'Sunflower', artist: 'Post Malone, Swae Lee'),
      'Sunflower',
    );
    expect(lyricSpeaker(title: 'Intro'), 'Intro');
  });
}
