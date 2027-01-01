import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/contract/home_reader.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/home_answer.dart';
import 'package:hilody/src/online/domain/contract/online_output_exception.dart';

final scripts = DeclaredScripts('inst', {
  'music.search': 's.js',
  'music.stream': 'stream.js',
  'music.home': 'home.js',
  'music.genre': 'genre.js',
  'new': 'gen.js',
  'top': 'top.js',
  'dup1': 'two.js',
  'dup2': 'two.js',
  'sneaky': 'stream.js',
});

HomeRead read(Object? v) => readHomeOutput(jsonEncode(v), scripts);
Map<String, Object?> tab(String title, Object? script, [Object? input]) => {
  'title': title,
  'script': script,
  'input': ?input,
};

void main() {
  test('a 3-tab array reads as tabs bound to the install', () {
    final r = read([
      tab('New', 'gen.js', 'a'),
      tab('Top', 'top'),
      tab('X', 'new'),
    ]);
    final tabs = (r.answer as HomeTabs).tabs;
    expect(tabs.map((t) => t.title), ['New', 'Top', 'X']);
    expect(tabs.first.call.script, 'new');
    expect(tabs.first.call.input, 'a');
    expect(tabs[1].call.input, '');
    expect(tabs.every((t) => t.call.installId == 'inst'), isTrue);
    expect(r.rejectionSummary, isNull);
  });

  test('unusable scripts and titles are dropped', () {
    final r = read([
      tab('a', 'music.stream'),
      tab('b', 'stream.js'),
      tab('c', 'music.home'),
      tab('d', 'music.genre'),
      tab('e', 'undeclared'),
      tab('f', 'two.js'),
      tab('g', '../a.js'),
      tab('h', 'sneaky'),
      tab('', 'new'),
      tab('x' * 51, 'new'),
      tab('ok', 'new', 'a' * 9000),
      tab('fine', 'new'),
    ]);
    expect((r.answer as HomeTabs).tabs.single.title, 'fine');
    expect(r.notes, hasLength(11));
  });

  test('21 tabs read as 20 and one note', () {
    final r = read(List.generate(21, (i) => tab('t$i', 'new')));
    expect((r.answer as HomeTabs).tabs, hasLength(20));
    expect(r.notes, ['1 tabs over the limit of 20']);
  });

  test('no usable tab throws', () {
    expect(
      () => read([tab('a', 'music.stream')]),
      throwsA(
        isA<OnlineOutputException>().having(
          (e) => e.reason,
          'reason',
          'home has no usable tab',
        ),
      ),
    );
  });

  test('an object reads as a page, a scalar throws', () {
    final r = read({
      'items': [
        {'id': '1', 'title': 'T'},
      ],
      'rank': true,
    });
    final page = (r.answer as HomePage).page;
    expect(page.flat, isTrue);
    expect(page.sections.single.ranked, isTrue);
    expect(() => read('x'), throwsA(isA<OnlineOutputException>()));
  });

  test('tabs: only the first 80 raw entries are walked', () {
    expect(
      () => read([
        for (var i = 0; i < 80; i++) <String, Object?>{},
        tab('late', 'new'),
      ]),
      throwsA(
        isA<OnlineOutputException>().having(
          (e) => e.reason,
          'reason',
          'home has no usable tab',
        ),
      ),
    );
  });
}
