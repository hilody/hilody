import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/autoeq_source.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/domain/headphones.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/net/net_policy.dart';

import '../support/fake_autoeq.dart';

List<String> _names(List<Headphone> list) => [for (final h in list) h.name];

Headphone _named(String name) => Headphone(
  name: name,
  path: ['s', 'over-ear', name],
  kind: HeadphoneKind.overEar,
  source: 's',
);

void main() {
  group('INDEX.md', () {
    test('reads name, path, kind and who measured it', () {
      final list = parseHeadphoneIndex(headphoneIndex);
      expect(_names(list), [
        '1Custom SA02',
        '1MORE Aero (ANC On)',
        'Apple EarPods',
        'Sennheiser HD 600',
      ]);
      expect(list[1].path, [
        'HypetheSonics',
        'GRAS RA0045 in-ear',
        '1MORE Aero (ANC On)',
      ]);
      expect(
        [for (final h in list) h.kind],
        [
          HeadphoneKind.inEar,
          HeadphoneKind.inEar,
          HeadphoneKind.earbud,
          HeadphoneKind.overEar,
        ],
      );
      expect(
        [for (final h in list) h.source],
        ['crinacle', 'HypetheSonics', 'Super Review', 'oratory1990'],
      );
    });

    test('the rig is kept only where name, kind and source repeat', () {
      final list = parseHeadphoneIndex('''
- [Zero](./crinacle/711%20in-ear/Zero) by crinacle on 711
- [Zero](./crinacle/4620%20in-ear/Zero) by crinacle on Bruel & Kjaer 4620
- [Zero](./crinacle/over-ear/Zero) by crinacle on GRAS
- [Zero](./other/in-ear/Zero) by other on 711
- [One](./crinacle/711%20in-ear/One) by crinacle on 711
''');
      expect(
        [for (final h in list) h.rig],
        ['711', 'Bruel & Kjaer 4620', null, null, null],
      );
    });

    test('invisible and control characters are not shown; the path stays', () {
      final h = parseHeadphoneIndex(
        '- [A\u202eB\u0007\u200b](./s/over-ear/A%E2%80%8B) '
        'by s\u202e on r\u0007\n'
        '- [AB](./t/over-ear/AB) by s on r2\n',
      ).first;
      expect((h.name, h.source, h.rig), ('AB', 's', 'r'));
      expect(h.path.last, 'A\u200b');
    });

    test('an overlong line is skipped', () {
      final list = parseHeadphoneIndex(
        '- [Long](./a/over-ear/Long) by ${'s' * 1000}\n'
        '- [Fine](./a/over-ear/Fine) by x\n',
      );
      expect(_names(list), ['Fine']);
    });

    test('a strange line is skipped, the others stay', () {
      final list = parseHeadphoneIndex('''
- [No link] by x
- [Up](./a/over-ear/../Up) by x
- [Encoded up](./a/%2e%2e/over-ear/Up) by x
- [Slash](./a/over-ear/b%2F..%2Fc) by x
- [Back](./a/over-ear/b%5Cc) by x
- [Host](https://evil.example/a/over-ear/Host) by x
- [Root](.//evil.example/over-ear/Root) by x
- [Broken](./a/over-ear/%zz) by x
- [Alone](./over-ear) by x
- [Unknown kind](./a/speaker/Unknown) by x
- [${'n' * 201}](./a/over-ear/Long) by x
- [Fine](./a/over-ear/Fine) by x\r
''');
      expect(_names(list), ['Fine']);
    });
  });

  group('search', () {
    final all = [
      _named('Beyerdynamic DT 990 Sennheiser pads'),
      _named('Sennheiser HD 600'),
      _named('Sony WH-1000XM5'),
      _named('Sennheiser HD 650'),
      _named('Đàn Tai Nghe'),
    ];

    test('every word in any order, case aside', () {
      expect(_names(searchHeadphones(all, '600 SENNheiser')), [
        'Sennheiser HD 600',
      ]);
      expect(searchHeadphones(all, 'sony 600'), isEmpty);
    });

    test('names that start with the query first, else the list order', () {
      expect(_names(searchHeadphones(all, ' sennheiser ')), [
        'Sennheiser HD 600',
        'Sennheiser HD 650',
        'Beyerdynamic DT 990 Sennheiser pads',
      ]);
    });

    test('diacritics aside', () {
      expect(_names(searchHeadphones(all, 'dan')), ['Đàn Tai Nghe']);
      // Also when putting the names that start with the query first.
      expect(
        _names(searchHeadphones([_named('x dan'), _named('Đàn')], 'dan')),
        ['Đàn', 'x dan'],
      );
    });

    test('nothing typed keeps everything', () {
      expect(searchHeadphones(all, '  '), all);
    });
  });

  group('FixedBandEQ', () {
    test('levels are the response of the filters; Preamp is not used', () {
      expect(parseFixedBandEq(hd600Eq), hd600Levels);
    });

    test('a level past the range is clamped', () {
      final levels = parseFixedBandEq(
        hd600Eq.replaceFirst('Gain -6.5', 'Gain -20.0'),
      );
      expect(levels.last, -equalizerMaxDb);
    });

    final lines = hd600Eq.trim().split('\n');
    for (final (what, text) in [
      ('a missing filter', lines.sublist(0, 10).join('\n')),
      ('an eleventh filter', '$hd600Eq${lines.last}\n'),
      ('a wrong frequency', hd600Eq.replaceFirst('Fc 62 ', 'Fc 64 ')),
      ('another Q', hd600Eq.replaceFirst('Q 1.41', 'Q 0.70')),
      ('another filter type', hd600Eq.replaceFirst('PK', 'LSC')),
      ('NaN', hd600Eq.replaceFirst('Gain 6.9', 'Gain NaN')),
      ('infinity', hd600Eq.replaceFirst('Gain 6.9', 'Gain Infinity')),
      ('a gain past 30 dB', hd600Eq.replaceFirst('Gain 6.9', 'Gain 30.1')),
      ('a web page', '<html>Not found</html>'),
    ]) {
      test('$what is refused', () {
        expect(() => parseFixedBandEq(text), throwsFormatException);
      });
    }
  });

  group('source', () {
    test('asks raw.githubusercontent.com over https, capped', () async {
      final fetcher = FakeAutoEqFetcher();
      final source = AutoEqSource(fetcher);
      final list = await source.headphones();
      expect(await source.levels(list[1]), hd600Levels);
      const results =
          'https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results';
      expect(
        [for (final (uri, policy, max) in fetcher.asked) ('$uri', policy, max)],
        [
          ('$results/INDEX.md', NetPolicy.package, 4 * 1024 * 1024),
          (
            '$results/HypetheSonics/GRAS%20RA0045%20in-ear/'
                '1MORE%20Aero%20(ANC%20On)/'
                '1MORE%20Aero%20(ANC%20On)%20FixedBandEQ.txt',
            NetPolicy.package,
            8 * 1024,
          ),
        ],
      );
    });

    test('an answer from another host or over http is refused', () async {
      for (final from in [
        'https://evil.example/INDEX.md',
        'http://raw.githubusercontent.com/INDEX.md',
      ]) {
        final fetcher = FakeAutoEqFetcher()..finalUrl = Uri.parse(from);
        await expectLater(
          AutoEqSource(fetcher).headphones(),
          throwsFormatException,
        );
      }
    });

    test('a failed fetch and a list with no entry both throw', () async {
      await expectLater(
        AutoEqSource(FakeAutoEqFetcher()..offline = true).headphones(),
        throwsA(isA<FetchFailure>()),
      );
      await expectLater(
        AutoEqSource(FakeAutoEqFetcher(index: 'Rate limited')).headphones(),
        throwsFormatException,
      );
    });
  });

  test('the headphone preset is read back with a long or repeated name', () {
    const long = 'A headphone model whose name is well past forty characters';
    final stored = [
      {
        'id': '${equalizerHeadphoneIdPrefix}a/over-ear/x',
        'name': long,
        'gains': hd600Levels,
      },
      {'id': 'user-1', 'name': long.substring(0, 20), 'gains': hd600Levels},
    ];
    expect(
      [for (final p in equalizerPresetsSetting.decode(stored)) p.name],
      [long, long.substring(0, 20)],
    );
    stored[0]['name'] = 'Mine';
    stored[1]['name'] = 'mine';
    expect(equalizerPresetsSetting.decode(stored), hasLength(2));
  });
}
