import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/contract/autocomplete_reader.dart';
import 'package:hilody/src/online/data/contract/page_reader.dart';
import 'package:hilody/src/online/data/contract/stream_reader.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_output_exception.dart';
import 'package:hilody/src/online/domain/contract/stream_answer.dart';
import 'package:hilody/src/online/domain/tracks/cover_rule.dart';

const _containers = <String, Set<StreamContainer>>{
  'audius': {StreamContainer.mp3},
  'jamendo': {StreamContainer.mp3},
  'youtube': {StreamContainer.webm, StreamContainer.mp4},
  'bilibili': {StreamContainer.mp4},
  // SoundCloud answers HLS only.
  'soundcloud': {StreamContainer.hls},
  'zingmp3-source': {StreamContainer.mp3},
};

String _read(String slug, String script) =>
    File('test/online/fixtures/$slug/$script.json').readAsStringSync();

void main() {
  for (final slug in _containers.keys) {
    group('$slug fixtures', () {
      test('search reads with sections and track cards', () {
        final read = readSearchOutput(_read(slug, 'search'));
        if (slug == 'jamendo') {
          // Jamendo's filters carry `id` instead of `input`: all six are
          // dropped with a note, the cards read fine.
          expect(read.notes, hasLength(6));
          expect(read.notes, everyElement(startsWith('filter #')));
          expect(read.page.filters, isEmpty);
        } else {
          expect(read.notes, isEmpty);
        }
        expect(read.page.sections, isNotEmpty);
        final cards = [for (final s in read.page.sections) ...s.cards];
        final tracks = cards.where((c) => c.kind == OnlineCardKind.track);
        expect(tracks, isNotEmpty);
        for (final card in cards) {
          expect(card.id, isNotEmpty);
          expect(card.id, isNot(contains('://')));
        }
      });

      test('stream reads as a playable answer', () {
        final read = readStreamOutput(_read(slug, 'stream'));
        expect(read, isA<StreamPlayable>());
        final answer = (read as StreamPlayable).answer;
        expect(_containers[slug], contains(answer.container));
        expect(answer.url.query, 'fixture=1');
      });

      test('autocomplete follows the contract', () {
        final json = _read(slug, 'autocomplete');
        if (slug == 'jamendo') {
          // Jamendo answers {suggestions: [...]} instead of an array.
          expect(
            () => readAutocompleteOutput(json),
            throwsA(isA<OnlineOutputException>()),
          );
          return;
        }
        final list = readAutocompleteOutput(json);
        expect(list.length, inInclusiveRange(1, 10));
      });

      test('covers persist as https links', () {
        final read = readSearchOutput(_read(slug, 'search'));
        final cards = [for (final s in read.page.sections) ...s.cards];
        final persisted = [
          for (final c in cards)
            persistableCoverUrl(
              c.artworkUrl,
              typedHosts: const {},
              configValues: const [],
            ),
        ];
        for (final url in persisted.whereType<String>()) {
          expect(Uri.parse(url).scheme, 'https');
        }
        expect(persisted.whereType<String>(), isNotEmpty);
      });
    });
  }

  test('the first track card id of each search is a plain id', () {
    for (final slug in _manifestHosts.keys) {
      final read = readSearchOutput(_read(slug, 'search'));
      final first = [for (final s in read.page.sections) ...s.cards]
          .firstWhere((c) => c.kind == OnlineCardKind.track);
      expect(first.id, isNot(contains('/')));
    }
  });
}
