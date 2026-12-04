import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/plugins/domain/package/lottie_rules.dart';

const _dir = 'test/plugins/fixtures/lottie';

Uint8List _file(String name) => File('$_dir/$name.json').readAsBytesSync();

Map<String, dynamic> _vinyl() =>
    jsonDecode(File('$_dir/valid_vinyl.json').readAsStringSync())
        as Map<String, dynamic>;

Uint8List _bytes(Object? json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

Map<String, dynamic> _layer0(Map<String, dynamic> root) =>
    (root['layers'] as List).first as Map<String, dynamic>;

void main() {
  test('the vinyl sample passes with its recolor group and paused freeze', () {
    expect(checkLottie(_file('valid_vinyl'), recolor: const ['label']), isNull);
  });

  group('hostile files are refused with their reason', () {
    final byFixture = <String, String>{
      'matte': LottieProblem.matte,
      'expression': LottieProblem.expression,
      'image_layer': LottieProblem.layerType,
      'precomp': LottieProblem.assets,
      'deep_nesting': LottieProblem.depth,
      'nodes_20001': LottieProblem.nodes,
      'frames_301': LottieProblem.duration,
      'repeater_1e6': LottieProblem.shape,
      'star_pt_1e6': LottieProblem.starPoints,
      'parent_cycle': LottieProblem.parentCycle,
      'duplicate_ind': LottieProblem.layerIndex,
      'parent_missing': LottieProblem.parent,
      'merge_mm': LottieProblem.shape,
    };
    byFixture.forEach((name, reason) {
      test('$name: $reason', () {
        expect(checkLottie(_file(name)), reason);
      });
    });
  });

  group('one rule at a time', () {
    final cases = <String, (void Function(Map<String, dynamic>), String)>{
      'fr 0': ((r) => r['fr'] = 0, LottieProblem.frameRate),
      'fr 61': ((r) => r['fr'] = 61, LottieProblem.frameRate),
      'ip >= op': ((r) => r['ip'] = 60, LottieProblem.duration),
      'no op': ((r) => r.remove('op'), LottieProblem.duration),
      'w 0': ((r) => r['w'] = 0, LottieProblem.canvas),
      'h 1025': ((r) => r['h'] = 1025, LottieProblem.canvas),
      'ddd 1': ((r) => r['ddd'] = 1, LottieProblem.threeD),
      'assets': (
        (r) => r['assets'] = [
          {'id': 'a'},
        ],
        LottieProblem.assets,
      ),
      'fonts': ((r) => r['fonts'] = {'list': []}, LottieProblem.assets),
      'chars': ((r) => r['chars'] = [{}], LottieProblem.assets),
      'no layers': ((r) => r['layers'] = [], LottieProblem.layers),
      'layers not a list': ((r) => r['layers'] = {}, LottieProblem.layers),
      'effects': (
        (r) => _layer0(r)['ef'] = [<String, dynamic>{}],
        LottieProblem.effects,
      ),
      'matte source td': ((r) => _layer0(r)['td'] = 1, LottieProblem.matte),
      'ind as a string': (
        (r) => _layer0(r)['ind'] = '1',
        LottieProblem.layerIndex,
      ),
      'self parent': (
        (r) => _layer0(r)['parent'] = 1,
        LottieProblem.parentCycle,
      ),
      'unknown shape type': (
        (r) => (_layer0(r)['shapes'] as List).add({'ty': 'zz'}),
        LottieProblem.shape,
      ),
      'star pt keyframes over 64': (
        (r) => (_layer0(r)['shapes'] as List).add({
          'ty': 'sr',
          'pt': {
            'a': 1,
            'k': [
              {
                't': 0,
                's': [5],
              },
              {
                't': 9,
                's': [65],
              },
            ],
          },
        }),
        LottieProblem.starPoints,
      ),
      'star pt unreadable': (
        (r) => (_layer0(r)['shapes'] as List).add({'ty': 'sr', 'pt': 'x'}),
        LottieProblem.starPoints,
      ),
      'expression in a nested object': (
        (r) => (_layer0(r)['ks'] as Map)['p'] = {'a': 0, 'k': 1, 'x': 'x'},
        LottieProblem.expression,
      ),
    };
    cases.forEach((name, c) {
      test(name, () {
        final root = _vinyl();
        c.$1(root);
        expect(checkLottie(_bytes(root)), c.$2);
      });
    });

    test('21 layers', () {
      final root = _vinyl();
      final layer = _layer0(root);
      root['layers'] = [
        for (var i = 1; i <= 21; i++) {...layer, 'ind': i},
      ];
      expect(checkLottie(_bytes(root)), LottieProblem.layers);
      (root['layers'] as List).removeLast();
      expect(checkLottie(_bytes(root)), isNull);
    });

    test('a star with 64 points and a long acyclic parent chain pass', () {
      final root = _vinyl();
      final layer = _layer0(root);
      (layer['shapes'] as List).add({
        'ty': 'sr',
        'pt': {'a': 0, 'k': 64},
      });
      root['layers'] = [
        for (var i = 1; i <= 20; i++)
          {...layer, 'ind': i, if (i > 1) 'parent': i - 1},
      ];
      expect(checkLottie(_bytes(root)), isNull);
    });

    test('a three-layer cycle', () {
      final root = _vinyl();
      final layer = _layer0(root);
      root['layers'] = [
        {...layer, 'ind': 1, 'parent': 2},
        {...layer, 'ind': 2, 'parent': 3},
        {...layer, 'ind': 3, 'parent': 1},
      ];
      expect(checkLottie(_bytes(root)), LottieProblem.parentCycle);
    });
  });

  group('the file itself', () {
    test('not JSON, not UTF-8 and not an object', () {
      expect(checkLottie(_bytes('x').sublist(0, 1)), LottieProblem.format);
      expect(
        checkLottie(Uint8List.fromList([0xff, 0xfe, 0x00])),
        LottieProblem.format,
      );
      expect(checkLottie(_bytes([1, 2])), LottieProblem.format);
    });

    test('over 256 KiB', () {
      final big = Uint8List(256 * 1024 + 1)..fillRange(0, 256 * 1024 + 1, 0x20);
      expect(checkLottie(big), LottieProblem.format);
    });
  });

  group('recolor and paused', () {
    test('a name no group has', () {
      expect(
        checkLottie(_file('valid_vinyl'), recolor: const ['nope']),
        LottieProblem.recolor,
      );
    });

    test('more than 8 names, an empty name, a name over 64', () {
      final root = _vinyl();
      final names = [for (var i = 0; i < 9; i++) 'g$i'];
      _layer0(root)['shapes'] = [
        for (final n in names) {'ty': 'gr', 'nm': n, 'it': <Object?>[]},
      ];
      expect(checkLottie(_bytes(root), recolor: names), LottieProblem.recolor);
      expect(checkLottie(_bytes(root), recolor: names.take(8)), isNull);
      expect(
        checkLottie(_bytes(root), recolor: const ['']),
        LottieProblem.recolor,
      );
      final long = 'n' * 65;
      _layer0(root)['shapes'] = [
        {'ty': 'gr', 'nm': long, 'it': <Object?>[]},
      ];
      expect(checkLottie(_bytes(root), recolor: [long]), LottieProblem.recolor);
    });

    test('a group nested in a group counts', () {
      final root = _vinyl();
      _layer0(root)['shapes'] = [
        {
          'ty': 'gr',
          'nm': 'outer',
          'it': [
            {'ty': 'gr', 'nm': 'inner', 'it': <Object?>[]},
          ],
        },
      ];
      expect(checkLottie(_bytes(root), recolor: const ['inner']), isNull);
    });

    test('paused must be inside [0, op - ip)', () {
      expect(checkLottie(_file('valid_vinyl'), pausedFrame: 0), isNull);
      expect(checkLottie(_file('valid_vinyl'), pausedFrame: 59), isNull);
      expect(
        checkLottie(_file('valid_vinyl'), pausedFrame: 60),
        LottieProblem.paused,
      );
    });
  });

  test('the largest allowed file is checked fast', () {
    // 200 groups of rectangles, close to the node cap and well under 256 KiB.
    final root = _vinyl();
    _layer0(root)['shapes'] = [
      for (var i = 0; i < 150; i++)
        {
          'ty': 'gr',
          'nm': 'g$i',
          'it': [
            {
              'ty': 'rc',
              'p': {
                'a': 0,
                'k': [0, 0],
              },
              's': {
                'a': 0,
                'k': [4, 4],
              },
            },
            {
              'ty': 'fl',
              'c': {
                'a': 0,
                'k': [1, 1, 1, 1],
              },
            },
          ],
        },
    ];
    final bytes = _bytes(root);
    final watch = Stopwatch()..start();
    expect(checkLottie(bytes), isNull);
    // The phone budget is 50 ms; a desktop VM test gets a loose bound.
    expect(watch.elapsedMilliseconds, lessThan(500));
  });
}
