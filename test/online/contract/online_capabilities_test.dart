import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';

void main() {
  test('every optional script sets its flag', () {
    final c = OnlineCapabilities.fromScripts([
      'music.search',
      'music.stream',
      'music.suggest',
      'music.home',
      'music.genre',
      'music.album',
      'music.playlist',
      'music.artist',
      'music.related',
      'music.link',
    ]);
    expect([
      c.autocomplete,
      c.home,
      c.genre,
      c.album,
      c.playlist,
      c.artist,
      c.related,
      c.resolve,
    ], everyElement(isTrue));
  });

  test('without stream nothing plays and there is no radio', () {
    final view = OnlineCapabilities.fromScripts([
      'music.search',
      'music.related',
    ]);
    expect((view.plays, view.radio), (false, false));
    final playing = OnlineCapabilities.fromScripts([
      'music.search',
      'music.stream',
      'music.related',
    ]);
    expect((playing.plays, playing.radio), (true, true));
    expect(const OnlineCapabilities().plays, isTrue);
  });

  test('search and stream alone offer nothing more', () {
    final c = OnlineCapabilities.fromScripts(['music.search', 'music.stream']);
    expect([
      c.autocomplete,
      c.home,
      c.genre,
      c.album,
      c.playlist,
      c.artist,
      c.related,
      c.resolve,
    ], everyElement(isFalse));
  });
}
