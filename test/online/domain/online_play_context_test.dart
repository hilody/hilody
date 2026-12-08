import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/tracks/online_play_context.dart';

void main() {
  test('a list outside an album, playlist or artist page is the plugin', () {
    expect(
      onlinePlayContext('YouTube'),
      const PlayContext(PlayContextKind.queue, label: 'YouTube'),
    );
  });

  test('an album, playlist or artist page is named after the page', () {
    for (final (card, kind) in [
      (OnlineCardKind.album, PlayContextKind.album),
      (OnlineCardKind.playlist, PlayContextKind.playlist),
      (OnlineCardKind.artist, PlayContextKind.artist),
    ]) {
      final context = onlinePlayContext(
        'YouTube',
        page: (kind: card, title: 'After Hours'),
      );
      expect(context, PlayContext(kind, label: 'After Hours · YouTube'));
      // A library key must never come from an online page.
      expect(context.ref, isNull);
    }
  });

  test('names are trimmed; a blank page title is a queue of the plugin', () {
    expect(
      onlinePlayContext(
        ' YouTube ',
        page: (kind: OnlineCardKind.album, title: '  Divide '),
      ).label,
      'Divide · YouTube',
    );
    final blank = onlinePlayContext(
      ' YouTube ',
      page: (kind: OnlineCardKind.album, title: ' '),
    );
    expect(blank, const PlayContext(PlayContextKind.queue, label: 'YouTube'));
  });

  test('a track page is no album: the plugin names the queue', () {
    expect(
      onlinePlayContext(
        'YouTube',
        page: (kind: OnlineCardKind.track, title: 'Blinding Lights'),
      ),
      const PlayContext(PlayContextKind.queue, label: 'YouTube'),
    );
  });

  test('a blank plugin name leaves the queue unnamed', () {
    expect(onlinePlayContext('  '), const PlayContext(PlayContextKind.queue));
  });

  test('the plugin name is left out when blank or the same as the page', () {
    for (final (plugin, label) in [
      ('', 'Audius'),
      ('  ', 'Audius'),
      ('Audius', 'Audius'),
      ('audius ', 'Audius'),
    ]) {
      final context = onlinePlayContext(
        plugin,
        page: (kind: OnlineCardKind.artist, title: 'Audius'),
      );
      expect(context, PlayContext(PlayContextKind.artist, label: label));
      expect(context.label, isNot(contains('·')));
    }
  });

  test('a blank title or plugin never leaves a stray separator', () {
    expect(
      onlinePlayContext(
        'YouTube',
        page: (kind: OnlineCardKind.artist, title: ''),
      ).label,
      'YouTube',
    );
    expect(
      onlinePlayContext(
        '',
        page: (kind: OnlineCardKind.playlist, title: 'Chill Hits'),
      ).label,
      'Chill Hits',
    );
  });
}
