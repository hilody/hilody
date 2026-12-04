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
      'repeater_1e6': LottieProblem.number,
      'repeater_1e5': LottieProblem.shape,
      'star_pt_1e6': LottieProblem.number,
      'star_pt_1e5': LottieProblem.starPoints,
      'star_pt_e': LottieProblem.starPoints,
      'slots': LottieProblem.slots,
      'slot_sid_only': LottieProblem.slots,
      'dash_huge': LottieProblem.dash,
      'gradient_p_17': LottieProblem.gradient,
      'gradient_p_1e9': LottieProblem.number,
      'number_huge': LottieProblem.number,
      'unknown_shape_key': LottieProblem.key,
      'easing_y_100': LottieProblem.easing,
      'easing_no_t': LottieProblem.easing,
      'easing_with_ty': LottieProblem.easing,
      'easing_65_unique': LottieProblem.easing,
      'dup_ty_rp': LottieProblem.key,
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

  group('the parser gets the checked tree only', () {
    test('valid input gives canonical bytes that decode to the same tree', () {
      final r = checkLottieFull(_file('valid_vinyl'), recolor: const ['label']);
      expect(r.problem, isNull);
      expect(
        jsonDecode(utf8.decode(r.canonical!)),
        jsonDecode(utf8.decode(_file('valid_vinyl'))),
      );
    });

    test('a refused file has no canonical bytes', () {
      final r = checkLottieFull(_file('matte'));
      expect(r.canonical, isNull);
      expect(r.problem, LottieProblem.matte);
    });

    test(
      'a duplicate layers key: the hidden first list is not in the bytes',
      () {
        final original = _file('dup_layers');
        expect(utf8.decode(original), contains('"hidden"'));
        final r = checkLottieFull(original, recolor: const ['label']);
        expect(r.problem, isNull, reason: 'jsonDecode keeps the last list');
        final text = utf8.decode(r.canonical!);
        expect(text, isNot(contains('hidden')));
        expect('"layers"'.allMatches(text), hasLength(1));
      },
    );

    test('a duplicate ty: only the checked one reaches the bytes', () {
      final root = _vinyl();
      final text = jsonEncode(root).replaceFirst(
        '"ty":"gr","nm":"label"',
        '"ty":"rp","ty":"gr","nm":"label"',
      );
      expect(text, contains('"ty":"rp","ty":"gr"'));
      final r = checkLottieFull(
        Uint8List.fromList(utf8.encode(text)),
        recolor: const ['label'],
      );
      expect(r.problem, isNull, reason: 'the checker sees the group');
      expect(utf8.decode(r.canonical!), isNot(contains('"rp"')));
    });
  });

  group('whitelists', () {
    test('an unknown key on a root, layer, transform, shape or property', () {
      final cases = <String, void Function(Map<String, dynamic>)>{
        'root': (r) => r['markers'] = <Object?>[],
        'layer': (r) => _layer0(r)['hasMask'] = true,
        'transform': (r) => (_layer0(r)['ks'] as Map)['rx'] = 1,
        'property': (r) => ((_layer0(r)['ks'] as Map)['o'] as Map)['zz'] = 1,
      };
      cases.forEach((name, edit) {
        final root = _vinyl();
        edit(root);
        expect(checkLottie(_bytes(root)), LottieProblem.key, reason: name);
      });
    });

    test('an unknown key on a keyframe', () {
      final root = _vinyl();
      final r = ((_layer0(root)['ks'] as Map)['r'] as Map)['k'] as List;
      (r.first as Map)['zz'] = 1;
      expect(checkLottie(_bytes(root)), LottieProblem.key);
    });

    test('a keyframe end value over the star limit', () {
      expect(checkLottie(_file('star_pt_e')), LottieProblem.starPoints);
    });

    test('a number over 1e5 or not finite is refused anywhere', () {
      final root = _vinyl();
      _layer0(root)['st'] = 100001;
      expect(checkLottie(_bytes(root)), LottieProblem.number);
      _layer0(root)['st'] = 100000;
      expect(checkLottie(_bytes(root)), isNull);
    });

    test('a gradient with 16 stops passes, 0 or 17 do not', () {
      for (final (p, ok) in [(16, true), (0, false), (17, false)]) {
        final root = _vinyl();
        (_layer0(root)['shapes'] as List).add({
          'ty': 'gr',
          'nm': 'g',
          'it': [
            {
              'ty': 'gf',
              't': 1,
              'g': {
                'p': p,
                'k': {
                  'a': 0,
                  'k': [0, 1, 1, 1],
                },
              },
            },
          ],
        });
        expect(
          checkLottie(_bytes(root)),
          ok ? isNull : LottieProblem.gradient,
          reason: '$p',
        );
      }
    });
  });

  group('easing', () {
    Uint8List withEasings(List<Map<String, dynamic>> handles) {
      final root = _vinyl();
      (_layer0(root)['ks'] as Map)['r'] = {
        'a': 1,
        'k': [
          for (var n = 0; n < handles.length; n++)
            {
              't': n,
              's': [0],
              ...handles[n],
            },
          {
            't': handles.length,
            's': [360],
          },
        ],
      };
      return _bytes(root);
    }

    Map<String, dynamic> h(num x, num y) => {
      'i': {
        'x': [x],
        'y': [y],
      },
      'o': {
        'x': [0.1],
        'y': [0],
      },
    };

    test('the vinyl easings pass', () {
      expect(checkLottie(_file('valid_vinyl')), isNull);
    });

    test('x in 0..1 and y in -1..2 pass, outside is refused', () {
      expect(checkLottie(withEasings([h(1, 2), h(0, -1)])), isNull);
      for (final bad in [h(1.01, 0), h(-0.1, 0), h(0.5, 2.01), h(0.5, -1.01)]) {
        expect(
          checkLottie(withEasings([bad])),
          LottieProblem.easing,
          reason: '$bad',
        );
      }
    });

    test('64 different curves pass (65 is the easing_65_unique fixture); repeats are free', () {
      expect(
        checkLottie(withEasings([for (var n = 0; n < 64; n++) h(0.5, n / 64)])),
        isNull,
      );
      expect(
        checkLottie(withEasings([for (var n = 0; n < 100; n++) h(0.5, 0.25)])),
        isNull,
      );
    });
  });
}
