import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/contract/page_reader.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';

final scripts = DeclaredScripts('inst', {'music.stream': 's.js'});

PageRead read(Object? v, {String? inputNext}) =>
    readPageOutput(jsonEncode(v), scripts: scripts, inputNext: inputNext);

Map<String, Object?> c(Object id) => {'id': '$id', 'title': 'T$id'};

void main() {
  test('items and next', () {
    final r = read({
      'items': [c(1), c(2)],
      'next': 'n2',
    });
    expect(r.page.sections.single.cards, hasLength(2));
    expect(r.page.next, 'n2');
    expect(r.page.sections.single.ranked, isFalse);
  });

  test('an extra title is ignored', () {
    final r = read({
      'title': 'Similar',
      'items': [c(1)],
    });
    expect(r.page.sections.single.cards, hasLength(1));
    expect(r.notes, isEmpty);
  });

  test('a next equal to the input next is dropped', () {
    final r = read({
      'items': [c(1)],
      'next': 'n2',
    }, inputNext: 'n2');
    expect(r.page.next, isNull);
  });

  test('a flat list with rank: true is ranked', () {
    final r = read({
      'items': [c(1)],
      'rank': true,
    });
    expect(r.page.sections.single.ranked, isTrue);
  });
}
