import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/catalog/suggested_repo.dart';

Uint8List _bytes(Object? json) => utf8.encode(jsonEncode(json));

Map<String, Object?> _entry(
  String id, {
  Object? name,
  Object? url,
  Object? contains = const ['plugin'],
  Object? description,
  Object? coveredBy,
}) => {
  'name': name ?? id,
  'url': url ?? 'https://$id.example.com/plugins.json',
  'contains': contains,
  'description': ?description,
  'coveredBy': ?coveredBy,
};

List<SuggestedRepo>? _parse(List<Object?> repos, {Object? version = 1}) =>
    parseSuggestedRepos(_bytes({'version': version, 'repos': repos}));

/// Parses [bad] between two good entries and returns the names that stay.
List<String> _around(Object? bad) => [
  for (final r in _parse([_entry('before'), bad, _entry('after')])!) r.name,
];

void main() {
  test('reads a full list', () {
    final repos = _parse([
      _entry(
        'one',
        contains: ['plugin', 'skin'],
        description: {'vi': 'Một', 'en': 'One'},
        coveredBy: ['https://OTHER.example.com:443/a.json', 'nonsense', 3],
      ),
      _entry('two', contains: ['skin']),
    ])!;
    expect(repos.map((r) => r.name), ['one', 'two']);
    expect(repos.first.url, 'https://one.example.com/plugins.json');
    expect(repos.first.kinds, {
      SuggestedRepoKind.plugin,
      SuggestedRepoKind.skin,
    });
    expect(repos.first.description, {'vi': 'Một', 'en': 'One'});
    expect(repos.first.coveredBy, {'https://other.example.com/a.json'});
    expect(repos.last.kinds, {SuggestedRepoKind.skin});
    expect(repos.last.description, isEmpty);
    expect(repos.last.coveredBy, isEmpty);
  });

  test('not a list this app reads: null', () {
    final good = [_entry('one')];
    expect(parseSuggestedRepos(utf8.encode('{')), isNull);
    expect(parseSuggestedRepos(Uint8List.fromList([0xff])), isNull);
    expect(parseSuggestedRepos(_bytes(good)), isNull);
    expect(_parse(good, version: 2), isNull);
    expect(parseSuggestedRepos(_bytes({'version': 1})), isNull);
    final text = jsonEncode({'version': 1, 'repos': good});
    Uint8List padded(int length) => utf8.encode(text.padRight(length));
    expect(parseSuggestedRepos(padded(maxSuggestedReposBytes)), hasLength(1));
    expect(parseSuggestedRepos(padded(maxSuggestedReposBytes + 1)), isNull);
    expect(_parse([]), isEmpty);
  });

  test('an entry that is not usable is dropped, the others stay', () {
    final bad = [
      'text',
      _entry('x', url: 'http://x.example.com/plugins.json'),
      _entry('x', url: 'https://192.168.1.5/plugins.json'),
      _entry('x', url: 'https://nas.lan/plugins.json'),
      _entry('x', url: 'https://nas/'),
      _entry('x', url: 'https://127.1/'),
      _entry('x', url: 'https://2130706433/'),
      _entry('x', url: 'https://0x7f.0x1/'),
      _entry('x', url: 'https://router.home/'),
      _entry('x', url: 'https://user@host.example.com/plugins.json'),
      _entry('x', url: 5),
      _entry('x', url: 'https://x.example.com/${'a' * 300}'),
    ];
    for (final entry in bad) {
      expect(_around(entry), ['before', 'after'], reason: '$entry');
    }
  });

  test('the same address twice: the first stays', () {
    final repos = _parse([
      _entry('first', url: 'https://same.example.com/p.json'),
      _entry('second', url: 'https://SAME.example.com:443/p.json'),
    ])!;
    expect(repos.map((r) => r.name), ['first']);
  });

  test('names are cleaned and limited', () {
    expect(_around(_entry('x', name: 'Evil\u202Ename')), [
      'before',
      'Evilname',
      'after',
    ]);
    expect(_around(_entry('x', name: '')), ['before', 'after']);
    expect(_around(_entry('x', name: 'a' * 81)), ['before', 'after']);
    expect(_around(_entry('x', name: 'a' * 80)), hasLength(3));
  });

  test('unknown kinds are skipped; without a known one the entry goes', () {
    final repos = _parse([
      _entry('one', contains: ['theme', 'skin']),
    ])!;
    expect(repos.single.kinds, {SuggestedRepoKind.skin});
    expect(_around(_entry('x', contains: ['theme'])), ['before', 'after']);
    expect(
      _parse([
        _entry('one', contains: ['skill']),
      ])!.single.kinds,
      {SuggestedRepoKind.skill},
    );
    expect(_around(_entry('x', contains: 'skin')), ['before', 'after']);
  });

  test('description: the language, else English, else any', () {
    SuggestedRepo of(Object? description) =>
        _parse([_entry('one', description: description)])!.single;
    expect(of({'vi': '', 'en': 'English'}).descriptionFor('vi'), 'English');
    expect(of({'vi': 'a' * 201, 'en': 'E'}).descriptionFor('vi'), 'E');
    expect(of({'de': 'D', 'en': 'E'}).descriptionFor('fr'), 'E');
    expect(of({'fr': 'Français'}).descriptionFor('vi'), 'Français');
    expect(of(null).descriptionFor('vi'), '');
  });

  test('stops after the limit of usable entries', () {
    final repos = _parse([
      for (var i = 0; i < 25; i++) i == 2 ? 'bad' : _entry('r$i'),
    ])!;
    expect(repos, hasLength(maxSuggestedRepos));
    expect(repos.last.name, 'r20');
  });

  test('by Hilody is decided by the address alone', () {
    bool byHilody(String url) =>
        _parse([_entry('x', name: 'Hilody', url: url)])!.single.isByHilody;
    expect(
      byHilody('https://RAW.githubusercontent.com:443/hilody/x.json'),
      isTrue,
    );
    for (final url in [
      'https://hilody.example.com/x.json',
      'https://raw.githubusercontent.com/hilody-fake/x.json',
      'https://raw.githubusercontent.com/hilody/../evil/x.json',
      'https://raw.githubusercontent.com/hilody/%2e%2e/evil/x.json',
      'https://evil.example/https://raw.githubusercontent.com/hilody/x.json',
    ]) {
      expect(byHilody(url), isFalse, reason: url);
    }
  });
}
