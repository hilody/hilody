import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/contract/detail_reader.dart';
import 'package:hilody/src/online/data/contract/genre_reader.dart';
import 'package:hilody/src/online/data/contract/home_reader.dart';
import 'package:hilody/src/online/data/contract/page_reader.dart';
import 'package:hilody/src/online/data/contract/resolve_reader.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/home_answer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_output_exception.dart';

/// The script map of every streaming plugin's `plugin.json` (plugin versions:
/// audius 4, jamendo 1, bilibili 3, soundcloud 7, zingmp3-source 3); the tests
/// never read the plugins clone.
const _scriptMap = <String, String>{
  'music.search': 'search.js',
  'music.stream': 'stream.js',
  'music.home': 'home.js',
  'music.genre': 'genre.js',
  'music.album': 'album.js',
  'music.playlist': 'playlist.js',
  'music.artist': 'artist.js',
  'music.related': 'related.js',
  'music.suggest': 'autocomplete.js',
  'music.link': 'resolve.js',
};

const _allFiles = [
  'search',
  'stream',
  'autocomplete',
  'home',
  'genre-list',
  'genre-page',
  'album',
  'playlist',
  'artist',
  'related',
  'resolve',
];

/// Files a plugin has no fixture for, and why (see the fixtures README).
const _skipped = <String, Set<String>>{
  // Its genre list is a tile object without `input`, and no home or search
  // card is a playlist.
  'jamendo': {'genre-page', 'playlist'},
};

const _slugs = [
  'audius',
  'jamendo',
  'bilibili',
  'soundcloud',
  'zingmp3-source',
];

/// The path each plugin's `resolve` fixture links to, per kind: the recorder
/// resolves a track card link, so each must be a track path.
const _trackPath = <String, String>{
  'audius': r'^https://audius\.co/[^/]+/[^/]+$',
  'jamendo': r'^https://www\.jamendo\.com/track/\d+',
  'bilibili': r'^https://www\.bilibili\.com/video/BV',
  'soundcloud': r'^https://soundcloud\.com/[^/]+/[^/]+$',
  'zingmp3-source': r'^https://zingmp3\.vn/bai-hat/',
};

String? _read(String slug, String file) {
  final f = File('test/online/fixtures/$slug/$file.json');
  return f.existsSync() ? f.readAsStringSync() : null;
}

void main() {
  for (final slug in _slugs) {
    group('$slug browse fixtures', () {
      test('every expected file exists and every skipped one does not', () {
        final skipped = _skipped[slug] ?? const <String>{};
        for (final file in _allFiles) {
          expect(
            _read(slug, file) != null,
            !skipped.contains(file),
            reason: '$slug/$file',
          );
        }
      });
      final scripts = DeclaredScripts('fixture-$slug', _scriptMap);

      // Every recorded output reads without a dropped part.
      void noNotes(String file, List<String> notes) => expect(notes, isEmpty);

      test('home reads as a page with cards or as tabs', () {
        final json = _read(slug, 'home')!;
        if (slug == 'jamendo') {
          // Jamendo's home answered `{sections: []}` when recorded (its
          // listing calls returned nothing); an empty page is refused.
          expect(
            () => readHomeOutput(json, scripts),
            throwsA(isA<OnlineOutputException>()),
          );
          return;
        }
        final read = readHomeOutput(json, scripts);
        noNotes('home', read.notes);
        final answer = read.answer;
        if (answer is HomePage) {
          expect(answer.page.sections, isNotEmpty);
          expect(answer.page.sections.expand((s) => s.cards), isNotEmpty);
        } else {
          expect((answer as HomeTabs).tabs, isNotEmpty);
        }
      });

      final listJson = _read(slug, 'genre-list')!;
      test('genre list is canonical or refused as a tile object', () {
        final decoded = jsonDecode(listJson);
        if (decoded is! List) {
          // Jamendo's tiles are an object with `items`; no genre page exists.
          expect(_read(slug, 'genre-page'), isNull);
          expect(
            () => readGenreListOutput(listJson, scripts),
            throwsA(isA<OnlineOutputException>()),
          );
          return;
        }
        final read = readGenreListOutput(listJson, scripts);
        noNotes('genre-list', read.notes);
        expect(read.list.groups, isNotEmpty);
        expect(read.list.groups.expand((g) => g.genres), isNotEmpty);
      });

      test('genre page lists cards that are not the genre list inputs', () {
        final json = _read(slug, 'genre-page');
        if (_skipped[slug]?.contains('genre-page') ?? false) return;
        final inputs = {
          for (final e in jsonDecode(listJson) as List)
            if (e is Map && e['input'] is String) e['input'] as String,
        };
        final read = readPageOutput(json!, scripts: scripts);
        noNotes('genre-page', read.notes);
        final cards = read.page.sections.expand((s) => s.cards).toList();
        expect(cards, isNotEmpty);
        expect(cards.map((c) => c.id).toSet().intersection(inputs), isEmpty);
      });

      for (final kind in ['album', 'playlist', 'artist']) {
        test('$kind reads with a titled header and content', () {
          if (_skipped[slug]?.contains(kind) ?? false) return;
          final json = _read(slug, kind)!;
          final read = readDetailOutput(json, scripts: scripts);
          noNotes(kind, read.notes);
          final detail = read.detail;
          expect(detail.header!.title.trim(), isNotEmpty);
          expect(detail.isEmpty, isFalse);
          if (kind != 'artist') expect(detail.tracks, isNotEmpty);
        });
      }

      test('related reads as a page of cards', () {
        final json = _read(slug, 'related')!;
        final read = readPageOutput(json, scripts: scripts);
        noNotes('related', read.notes);
        expect(read.page.sections.expand((s) => s.cards), isNotEmpty);
      });

      test('resolve reads as one card of the linked kind', () {
        final json = _read(slug, 'resolve')!;
        final url = (jsonDecode(json) as Map)['webUrl'] as String;
        expect(url, matches(RegExp(_trackPath[slug]!)));
        expect(readResolveOutput(json).kind, OnlineCardKind.track);
      });
    });
  }
}
