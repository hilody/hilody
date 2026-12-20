import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/menus/song_menu_header.dart';
import 'package:hilody/src/media/domain/track_art.dart';

import 'menu_fixtures.dart';

void main() {
  const art = TrackArt.local(coverKey: null, seed: 'x');

  test('a local song reads "artists · album" and has no note', () {
    final h = songMenuHeader(
      l10n,
      title: 'So What',
      art: art,
      artist: 'Miles',
      album: 'Blue',
    );
    expect(h.subtitle, 'Miles · Blue');
    expect(h.note, isNull);
  });

  test('a local song without an album shows the artist alone', () {
    final h = songMenuHeader(l10n, title: 'T', art: art, artist: 'Miles');
    expect(h.subtitle, 'Miles');
  });

  test('a remote song shows "artist · album" and "source · m:ss"', () {
    final h = songMenuHeader(
      l10n,
      title: 'Blinding Lights',
      art: art,
      artist: 'The Weeknd',
      album: 'After Hours',
      remote: true,
      sourceName: 'Audius',
      duration: const Duration(minutes: 3, seconds: 20),
    );
    expect(h.subtitle, 'The Weeknd · After Hours');
    expect(h.note, 'Audius · 3:20');
  });

  test('a remote song with no artist says "Unknown artist"', () {
    final h = songMenuHeader(
      l10n,
      title: 'T',
      art: art,
      artist: '',
      remote: true,
      sourceName: 'Audius',
    );
    expect(h.subtitle, 'Unknown artist');
    expect(h.note, 'Audius');
  });

  test('a removed plugin replaces the note', () {
    final h = songMenuHeader(
      l10n,
      title: 'T',
      art: art,
      artist: 'A',
      remote: true,
      sourceName: 'Audius',
      duration: const Duration(seconds: 5),
      pluginGone: true,
    );
    expect(h.note, 'Plugin removed · Audius');
  });
}
