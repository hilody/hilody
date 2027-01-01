import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/contract/detail_reader.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/contract/online_output_exception.dart';

final scripts = DeclaredScripts('inst', {
  'music.stream': 's.js',
  'more': 'm.js',
});

Map<String, Object?> t(Object id, [Map<String, Object?> over = const {}]) => {
  'id': '$id',
  'title': 'T$id',
  ...over,
};

DetailRead read(Object? v, {String? inputNext}) =>
    readDetailOutput(jsonEncode(v), scripts: scripts, inputNext: inputNext);

Matcher failsWith(String reason) => throwsA(
  isA<OnlineOutputException>().having((e) => e.reason, 'reason', reason),
);

void main() {
  const header = {
    'title': 'Divide',
    'artist': 'Ed Sheeran',
    'year': 2017,
    'trackCount': 2,
    'description': 'Third album',
    'artworkUrl': 'https://a.example/c.jpg',
  };

  test('wrapper and flat shapes read to the same model', () {
    final wrapper = read({
      'info': header,
      'tracks': [t(1), t(2)],
    }).detail;
    final flat = read({
      ...header,
      'items': [t(1), t(2)],
    }).detail;
    for (final d in [wrapper, flat]) {
      expect(d.header!.title, 'Divide');
      expect(d.header!.artists.single.name, 'Ed Sheeran');
      expect(d.header!.year, 2017);
      expect(d.header!.trackCount, 2);
      expect(d.header!.artworkUrl, 'https://a.example/c.jpg');
      expect(d.tracks.map((c) => c.id), ['1', '2']);
    }
  });

  test('header problems', () {
    expect(
      () => read({'info': <Object>[], 'tracks': <Object>[]}),
      failsWith('info must be an object'),
    );
    expect(
      () => read({
        'tracks': [t(1)],
      }),
      failsWith('detail title is not valid'),
    );
    expect(
      () => read(<Object>[]),
      failsWith('detail output must be an object'),
    );
    final h = read({'title': 'A', 'year': 99999, 'trackCount': -1})
        .detail
        .header!;
    expect(h.year, isNull);
    expect(h.trackCount, isNull);
    expect(read({'title': 'A', 'year': '2026'}).detail.header!.year, isNull);
  });

  test('later page has no header and ignores info', () {
    final d = read({
      'info': 5,
      'title': 'x',
      'tracks': [t(3)],
      'next': 'n3',
    }, inputNext: 'n2').detail;
    expect(d.header, isNull);
    expect(d.tracks.single.id, '3');
    expect(d.next, 'n3');
    expect(
      read({'tracks': <Object>[], 'next': 'n2'}, inputNext: 'n2').detail.next,
      isNull,
    );
  });

  test('tracks: 501 read as 500, albums refused, repeats dropped', () {
    final r = read({
      'title': 'A',
      'tracks': [for (var i = 0; i < 501; i++) t(i)],
    });
    expect(r.detail.tracks, hasLength(500));
    expect(r.notes, ['1 tracks over the limit of 500']);
    final m = read({
      'title': 'A',
      'tracks': [
        t(1, {'kind': 'album'}),
        t(2),
        t(2),
      ],
    });
    expect(m.detail.tracks, hasLength(1));
    expect(m.notes, ['track #1: not a track', 'track #3: repeated id']);
  });

  test('description is cleaned, collapsed and cut', () {
    String? desc(String s) =>
        read({'title': 'A', 'description': s}).detail.header!.description;
    expect(desc('a\r\nb\u{202E}\r\n\r\n\r\n\r\nc'), 'a\nb\n\nc');
    final long = read({'title': 'A', 'description': 'x' * 5001});
    expect(long.detail.header!.description!.runes, hasLength(5000));
    expect(long.notes, hasLength(1));
    expect(desc('\n' * 5000), isNull);
  });

  test('sections: lazy call carries the install, empty is valid', () {
    final d = read({
      'title': 'A',
      'tracks': [t(1)],
      'sections': [
        {'title': 'More', 'script': 'more', 'input': 'q'},
        {
          'items': [t(1)],
        },
      ],
    }).detail;
    expect(d.sections.first.lazy!.installId, 'inst');
    // The same id in tracks and in a section is kept in both.
    expect(d.sections.last.cards.single.id, '1');
    expect(d.tracks, hasLength(1));
    final e = read({'title': 'A', 'sections': <Object>[], 'tracks': <Object>[]})
        .detail;
    expect(e.isEmpty, isTrue);
    expect(d.isEmpty, isFalse);
    expect(
      read({
        'title': 'A',
        'sections': [
          {'script': 'more'},
        ],
      }).detail.isEmpty,
      isFalse,
    );
  });

  test('wrong types, walk bound, next cap, headerless flat page', () {
    expect(
      () => read({'title': 'A', 'tracks': 5}),
      failsWith('tracks must be an array'),
    );
    expect(
      () => read({'title': 'A', 'sections': {}}),
      failsWith('sections must be an array'),
    );
    expect(
      () => read({'title': 'A', 'next': 5}),
      failsWith('next must be a string or null'),
    );
    final walked = read({
      'title': 'A',
      'tracks': [for (var i = 0; i < 2000; i++) <String, Object?>{}, t('late')],
    });
    expect(walked.detail.tracks, isEmpty);
    expect(walked.dropped, greaterThan(0));
    final big = read({'title': 'A', 'next': 'n' * 9000});
    expect(big.detail.next, isNull);
    expect(big.notes, ['next is larger than 8192 bytes']);
    final flat = read({
      'items': [t(1)],
      'next': 'n3',
    }, inputNext: 'n2').detail;
    expect(flat.header, isNull);
    expect(flat.tracks.single.id, '1');
  });
}
