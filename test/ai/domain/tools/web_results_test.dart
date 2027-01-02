import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/tools/web_results.dart';

Map<String, Object?> _item([Map<String, Object?> over = const {}]) => {
  'title': 'Title',
  'url': 'https://example.com/a',
  'snippet': 'text',
  ...over,
};

String _answer(List<Object?> results) => jsonEncode({'results': results});

void main() {
  test('reads the fields, cleans and clips the text', () {
    final r = readWebResults(
      _answer([
        _item({
          'title': ' a\u202Eb\n ${'t' * 400}',
          'snippet': 'one \n\t two ${'s' * 2000}',
          'date': '2026-02-28',
          'extra': 1,
        }),
      ]),
      5,
    ).single;
    expect(r.title, startsWith('ab t'));
    expect(r.title.length, maxWebTitleRunes);
    expect(r.snippet, startsWith('one two s'));
    expect(r.snippet.length, maxWebSnippetRunes);
    expect(r.date, '2026-02-28');
  });

  test('drops an item with an address that is not a plain web page', () {
    final bad = [
      'javascript:alert(1)',
      'file:///etc/passwd',
      'tg://resolve?domain=x',
      'https://user@example.com/',
      'https:///no-host',
      'https://example.com/${'a' * (2049 - 'https://example.com/'.length)}',
    ];
    final results = readWebResults(
      _answer([
        for (final url in bad) _item({'url': url}),
        _item({'url': 'http://example.com/ok'}),
      ]),
      10,
    );
    expect([for (final r in results) r.url], ['http://example.com/ok']);
  });

  test('drops an item without a title or with a non-text snippet', () {
    final results = readWebResults(
      _answer([
        _item({'title': ' \u200B'}),
        _item({'snippet': null}),
        'text',
        _item({'snippet': ''}),
      ]),
      5,
    );
    expect(results.single.snippet, '');
  });

  test('a date that is not a real day in range drops only the date', () {
    for (final date in ['2026-02-30', '1989-12-31', '2101-01-01', 'today', 7]) {
      final r = readWebResults(
        _answer([
          _item({'date': date}),
        ]),
        5,
      ).single;
      expect(r.date, isNull, reason: '$date');
    }
  });

  test('keeps the first of one address and stops at the limit', () {
    final results = readWebResults(
      _answer([
        _item({'title': 'first', 'url': 'https://example.com/a#x'}),
        _item({'title': 'again', 'url': 'https://example.com/a#y'}),
        _item({'title': 'b', 'url': 'https://example.com/b'}),
        _item({'title': 'c', 'url': 'https://example.com/c'}),
      ]),
      2,
    );
    expect([for (final r in results) r.title], ['first', 'b']);
  });

  test('an empty list is no result; only broken items is an error', () {
    expect(readWebResults(_answer([]), 5), isEmpty);
    expect(
      () => readWebResults(
        _answer([
          _item({'url': 'ftp://x/'}),
        ]),
        5,
      ),
      throwsFormatException,
    );
  });

  test('refuses another shape and an oversized answer', () {
    for (final bad in ['nope', '[]', '{"results": {}}']) {
      expect(() => readWebResults(bad, 5), throwsFormatException, reason: bad);
    }
    final big = _answer([
      _item({'snippet': 'é' * (maxWebAnswerBytes ~/ 2)}),
    ]);
    expect(() => readWebResults(big, 5), throwsFormatException);
  });
}
