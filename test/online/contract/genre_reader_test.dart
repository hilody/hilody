import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/contract/genre_reader.dart';
import 'package:kanaru/src/online/domain/contract/declared_scripts.dart';
import 'package:kanaru/src/online/domain/contract/genre_list.dart';
import 'package:kanaru/src/online/domain/contract/online_output_exception.dart';

final scripts = DeclaredScripts('inst', {'genre': 'genre.js'});

GenreListRead read(Object? v) => readGenreListOutput(jsonEncode(v), scripts);

void main() {
  test('groups and colours, call is always genre', () {
    final r = read([
      {'title': 'Pop', 'input': 'p', 'group': 'Music', 'color': '#abc'},
      {'title': 'Rock', 'input': 'r', 'group': 'Music', 'color': '#FF0080'},
      {'title': 'Misc', 'input': 'm', 'script': 'x.js', 'color': 'red'},
      {'title': 'Bad', 'input': 'b', 'color': '#12345g'},
    ]);
    final g = r.list.groups;
    expect(g.map((e) => e.title), ['Music', null]);
    expect(g[0].genres[0].color, 0xAABBCC);
    expect(g[0].genres[1].color, 0xFF0080);
    expect(g[1].genres[0].call.script, 'genre');
    expect(g[1].genres[0].color, isNull);
    expect(g[1].genres[1].color, isNull);
    expect(
      g.expand((e) => e.genres).every((x) => x.call.installId == 'inst'),
      isTrue,
    );
  });

  test('entries without input or title are dropped', () {
    final r = read([
      {'title': 'A'},
      {'title': 'B', 'input': ''},
      {'input': 'x'},
      {'title': 'C', 'input': 'a' * 9000},
      {'title': 'D', 'input': 'd'},
    ]);
    expect(r.list.groups.single.genres.single.title, 'D');
    expect(r.notes, hasLength(4));
  });

  test('limits: 200 entries, 30 groups', () {
    final r = read([
      for (var i = 0; i < 250; i++) {'title': 't$i', 'input': 'i$i'},
    ]);
    expect(r.list.groups.single.genres, hasLength(200));
    final g = read([
      for (var i = 0; i < 35; i++) {'title': 't', 'input': 'i', 'group': 'g$i'},
    ]);
    expect(g.list.groups, hasLength(30));
    expect(g.notes, ['5 genres in groups over the limit of 30']);
  });

  test('objects and empty lists throw', () {
    for (final v in [
      {'items': <Object>[]},
      <Object>[],
      [<String, Object>{}],
    ]) {
      expect(() => read(v), throwsA(isA<OnlineOutputException>()));
    }
  });

  test('genres: only the first 800 raw entries are walked', () {
    expect(
      () => read([
        for (var i = 0; i < 800; i++) <String, Object?>{},
        {'title': 'late', 'input': 'x'},
      ]),
      throwsA(
        isA<OnlineOutputException>().having(
          (e) => e.reason,
          'reason',
          'genre list is empty',
        ),
      ),
    );
  });

  test('a long group is cut to 100 characters', () {
    final r = read([
      {'title': 'A', 'input': 'a', 'group': 'g' * 150},
    ]);
    expect(r.list.groups.single.title, 'g' * 100);
  });
}
