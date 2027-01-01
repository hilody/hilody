import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/contract/page_reader.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_output_exception.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';

final scripts = DeclaredScripts('inst', {
  'music.search': 's.js',
  'music.stream': 'stream.js',
  'more': 'more.js',
  'lz': 'lz.js',
});

Map<String, Object?> c(Object id) => {'id': '$id', 'title': 'T$id'};

PageRead page(Object? v, {bool lazyAnswer = false}) =>
    readPageOutput(jsonEncode(v), scripts: scripts, lazyAnswer: lazyAnswer);

void main() {
  test('lazy section and more.script are read with declared scripts', () {
    final r = page({
      'sections': [
        {'title': 'L', 'layout': 'shelf', 'script': 'lz', 'input': 'q'},
        {
          'items': [c(1)],
          'more': {'script': 'more.js', 'input': 'm', 'filter': 'f'},
        },
      ],
    });
    final lazy = r.page.sections[0];
    expect(lazy.cards, isEmpty);
    expect(lazy.lazy!.script, 'lz');
    expect(lazy.lazy!.input, 'q');
    expect(lazy.lazy!.installId, 'inst');
    final s = r.page.sections[1];
    expect(s.moreCall!.script, 'more');
    expect(s.moreFilter, isNull);
    expect(r.notes, isEmpty);
  });

  test('a lazy answer drops its own lazy sections and more.script', () {
    final r = page({
      'sections': [
        {'script': 'lz'},
        {
          'items': [c(1)],
          'more': {'script': 'more'},
        },
      ],
    }, lazyAnswer: true);
    expect(r.page.sections, hasLength(1));
    expect(r.page.sections.single.moreCall, isNull);
    expect(r.notes, [
      'section #1: lazy sections are not read',
      'section #2: more.script is not read',
    ]);
  });

  test('an invalid lazy script drops the section with a note', () {
    final r = page({
      'sections': [
        {'script': 'music.stream'},
        {
          'items': [c(1)],
        },
      ],
    });
    expect(r.page.sections, hasLength(1));
    expect(r.notes, ['section #1: script or input is not valid']);
  });

  test('filters are ignored on browse pages, read on search', () {
    final body = {
      'filters': [
        {'title': 'F', 'input': 'x'},
      ],
      'items': [c(1)],
    };
    expect(page(body).page.filters, isEmpty);
    expect(readSearchOutput(jsonEncode(body)).page.filters, hasLength(1));
  });

  test('rank: only a browse flat list is ranked', () {
    final flat = {
      'items': [c(1)],
      'rank': true,
    };
    expect(page(flat).page.sections.single.ranked, isTrue);
    expect(page(flat).page.flat, isTrue);
    expect(
      page({
        'items': [c(1)],
        'rank': 'yes',
      }).notes,
      ['rank must be true or false'],
    );
    expect(
      readSearchOutput(jsonEncode(flat)).page.sections.single.ranked,
      isFalse,
    );
    final sectionRank = page({
      'sections': [
        {
          'rank': true,
          'items': [c(1)],
        },
      ],
    });
    expect(sectionRank.page.sections.single.ranked, isFalse);
    expect(sectionRank.page.flat, isFalse);
  });

  test('search keeps its notes for lazy and more.script', () {
    final r = readSearchOutput(
      jsonEncode({
        'sections': [
          {'script': 'lz'},
          {
            'items': [c(1)],
            'more': {'script': 'x'},
          },
        ],
      }),
    );
    expect(r.notes, [
      'section #1: lazy sections are not read',
      'section #2: more.script is not read',
    ]);
    expect(r.page.sections.single.lazy, isNull);
  });

  test('1000 empty objects give 20 note texts and a count', () {
    final r = page({'items': List.generate(1000, (_) => <String, Object?>{})});
    expect(r.notes, hasLength(20));
    expect(r.dropped, greaterThan(0));
    expect(r.rejectionSummary, startsWith('${20 + r.dropped} dropped'));
  });

  test('a page needs sections or items', () {
    expect(
      () => page({}),
      throwsA(
        isA<OnlineOutputException>().having(
          (e) => e.reason,
          'reason',
          'page output has neither sections nor items',
        ),
      ),
    );
  });

  test('browse walks at most 800 raw cards, search walks all', () {
    final items = [
      for (var i = 0; i < 800; i++) <String, Object?>{},
      c('late'),
    ];
    final b = page({'items': items});
    expect(b.page.sections, isEmpty);
    // 800 invalid entries + the not-read note: 801 notes, 20 kept.
    expect(b.dropped, 781);
    final s = readSearchOutput(jsonEncode({'items': items}));
    expect(s.page.sections.single.cards.single.id, 'late');
    expect(s.page.flat, isFalse);
  });
}
