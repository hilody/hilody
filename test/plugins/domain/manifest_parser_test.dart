import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';

import 'chat_test_support.dart' show chatManifest;
import 'plugin_test_support.dart';

final _rlo = String.fromCharCode(0x202e);
final _zwsp = String.fromCharCode(0x200b);
final _lri = String.fromCharCode(0x2066);
final _bom = String.fromCharCode(0xfeff);
final _ps = String.fromCharCode(0x2029);

void main() {
  test('parses a full manifest, ignores unknown fields and keeps every '
      'script key', () {
    final json = validManifest()
      ..['future'] = 1
      ..['script'] = {
        'search': 'search.js',
        'lyrics': 'lyrics.js',
        'extra': 'extra.js',
      };
    (json['metadata']! as Map)
      ..['extra'] = true
      ..['network'] = {'anything': 1}
      ..['changelog'] = 'ignored'
      ..['regexp'] = r'^https://music\.example\.com/';
    final manifest = parseOk(json);
    expect(manifest.apiVersion, 1);
    expect(manifest.kind, PluginKind.lyrics);
    expect(manifest.name, 'Demo');
    expect(manifest.version, 3);
    expect(manifest.author, 'someone');
    expect(manifest.hosts, ['music.example.com']);
    expect(manifest.scripts.keys, ['search', 'lyrics', 'extra']);
    expect(manifest.scriptFiles, {'search.js', 'lyrics.js', 'extra.js'});
    expect(manifest.regexp, r'^https://music\.example\.com/');
    expect(manifest.translate, isNull);
    expect(manifest.config, isEmpty);
  });

  test('accepts a UTF-8 byte order mark', () {
    final text = '$_bom${jsonEncode(validManifest())}';
    expect(switch (parseManifest(text)) {
      Ok(:final value) => value.name,
      Err() => null,
    }, 'Demo');
  });

  group('plugin.json shape', () {
    for (final text in ['{nope', '', '[]', '"x"', 'null', '5']) {
      test('refuses "$text"', () {
        final result = parseManifest(text);
        expect(result, isA<Err<Object?, List<PackageProblem>>>());
        final problem = (result as Err<Object?, List<PackageProblem>>).error;
        expect(problem.single, isA<InvalidManifest>());
        expect(problem.single.detail, 'plugin.json');
      });
    }

    Map<String, Object?> withScript(String key, String file) => validManifest()
      ..['script'] = {'search': 'search.js', 'lyrics': 'lyrics.js', key: file};

    test('a script key of 64 characters is fine, 65 is refused', () {
      final ok = 'k' * 64;
      expect(parseOk(withScript(ok, 'x.js')).scripts, contains(ok));
      final bad = 'k' * 65;
      expectInvalid(withScript(bad, 'x.js'), 'script.$bad');
    });

    test('a script file stem of 100 characters is fine, 101 is refused', () {
      final ok = '${'f' * 100}.js';
      expect(parseOk(withScript('extra', ok)).scripts['extra'], ok);
      expectInvalid(withScript('extra', '${'f' * 101}.js'), 'script.extra');
    });

    test('refuses missing metadata and script objects', () {
      expectInvalid({'script': <String, Object?>{}}, 'metadata');
      expectInvalid(validManifest()..remove('script'), 'script');
      expectInvalid(validManifest()..['script'] = 'search.js', 'script');
    });
  });

  group('apiVersion and type', () {
    test('apiVersion 2 needs a newer app', () {
      final problem = problemOf(withMeta((m) => m['apiVersion'] = 2));
      expect(problem, isA<NeedsNewerApp>());
      expect(problem.detail, '2');
    });

    for (final bad in [0, -1, '1', 1.0, null, true]) {
      test('apiVersion $bad is invalid', () {
        expectInvalid(
          withMeta((m) => m['apiVersion'] = bad),
          'metadata.apiVersion',
        );
      });
    }

    for (final type in ['theme', 'source', 'chat', '', null, 5]) {
      test('type $type is an unsupported kind', () {
        final problem = problemOf(withMeta((m) => m['type'] = type));
        expect(problem, isA<UnsupportedKind>());
        expect(problem.detail, type is String ? type : '');
      });
    }

    test('an unsupported kind does not echo a non-string type', () {
      final problem = problemOf(withMeta((m) => m['type'] = {'a': 'x' * 1000}));
      expect(problem, isA<UnsupportedKind>());
      expect(problem.detail, '');
    });

    test('apiVersion is checked before the type', () {
      final problem = problemOf(
        withMeta((m) {
          m['apiVersion'] = 2;
          m['type'] = 'theme';
        }),
      );
      expect(problem, isA<NeedsNewerApp>());
    });
  });

  group('languages', () {
    test('are normalized keys', () {
      final m = parseOk(withMeta((m) => m['languages'] = ['vi', 'zh-Hant']));
      expect(m.languages, ['vie', 'zho']);
    });

    test('missing means global', () {
      expect(parseOk(validManifest()).languages, isEmpty);
    });

    for (final bad in [
      5,
      <String, Object?>{},
      'vi',
      [1, null],
    ]) {
      test('a bad value $bad keeps the package, global', () {
        expect(
          parseOk(withMeta((m) => m['languages'] = bad)).languages,
          isEmpty,
        );
      });
    }
  });

  group('name, version, author, description', () {
    test('name is trimmed and stripped of control characters', () {
      final m = parseOk(withMeta((m) => m['name'] = '  A\u0007B\n '));
      expect(m.name, 'AB');
    });

    for (final bad in ['', '   ', '\u0001', 'x' * 81, 5, null]) {
      test(
        'refuses name ${bad is String && bad.length > 10 ? 'x*81' : bad}',
        () {
          expectInvalid(withMeta((m) => m['name'] = bad), 'metadata.name');
        },
      );
    }

    test('a name of 80 characters is accepted', () {
      expect(parseOk(withMeta((m) => m['name'] = 'x' * 80)).name.length, 80);
    });

    for (final bad in [0, -3, 1000001, 2147483648, 1.5, '3', null]) {
      test('refuses version $bad', () {
        expectInvalid(withMeta((m) => m['version'] = bad), 'metadata.version');
      });
    }

    test('accepts version 1 and 1 000 000', () {
      expect(parseOk(withMeta((m) => m['version'] = 1)).version, 1);
      expect(parseOk(withMeta((m) => m['version'] = 1000000)).version, 1000000);
    });

    test('author and description are optional but length capped', () {
      final json = validManifest();
      (json['metadata']! as Map)
        ..remove('author')
        ..remove('description');
      final m = parseOk(json);
      expect(m.author, '');
      expect(m.description, '');
      expectInvalid(withMeta((m) => m['author'] = 'a' * 81), 'metadata.author');
      expectInvalid(
        withMeta((m) => m['description'] = 'd' * 501),
        'metadata.description',
      );
    });

    test('description keeps newlines', () {
      expect(
        parseOk(withMeta((m) => m['description'] = 'a\nb')).description,
        'a\nb',
      );
    });

    test('bidi controls and zero-width characters are removed', () {
      final m = parseOk(
        withMeta((m) {
          m['name'] = 'A${_rlo}B${_zwsp}C${_lri}D$_bom';
          m['author'] = 'x${_ps}y';
          m['description'] = 'a${_rlo}b\nc';
        }),
      );
      expect(m.name, 'ABCD');
      expect(m.author, 'xy');
      expect(m.description, 'ab\nc');
    });

    test('lengths count code points, not UTF-16 units', () {
      expect(
        parseOk(withMeta((m) => m['name'] = '😀' * 80)).name.runes.length,
        80,
      );
      expectInvalid(withMeta((m) => m['name'] = '😀' * 81), 'metadata.name');
    });

    test('a problem detail is cut and has no control characters', () {
      final long = InvalidManifest('${'a' * 300}\u0000\n');
      expect(long.detail.runes.length, 200);
      expect(InvalidManifest('a\u0000b$_rlo').detail, 'a?b?');
    });
  });

  group('hosts', () {
    test('are lower-cased, trimmed and deduplicated', () {
      final m = parseOk(
        withMeta(
          (m) => m['hosts'] = ['Music.Example.com', 'music.example.com '],
        ),
      );
      expect(m.hosts, ['music.example.com']);
    });

    for (final host in [
      '127.0.0.1',
      'localhost',
      'a.local',
      'http://x.com',
      'a.com:80',
    ]) {
      test('refuses host $host', () {
        final problem = problemOf(
          withMeta((m) => m['hosts'] = ['ok.example.com', host]),
        );
        expect(problem, isA<InvalidHost>());
        expect(problem.detail, host);
      });
    }

    test('are optional', () {
      expect(parseOk(withMeta((m) => m.remove('hosts'))).hosts, isEmpty);
      expect(parseOk(withMeta((m) => m['hosts'] = <String>[])).hosts, isEmpty);
    });

    for (final bad in [
      'a.com',
      [1],
      List.filled(21, 'a.com'),
    ]) {
      test('refuses a hosts value of $bad', () {
        expectInvalid(withMeta((m) => m['hosts'] = bad), 'metadata.hosts');
      });
    }

    test('accepts 20 hosts', () {
      final hosts = [for (var i = 0; i < 20; i++) 'h$i.example.com'];
      expect(parseOk(withMeta((m) => m['hosts'] = hosts)).hosts, hasLength(20));
    });
  });

  group('view-only music source', () {
    test('a streaming plugin without stream parses and does not play', () {
      final m = parseOk(
        streamingManifest(script: {'search': 'search.js'}),
      );
      expect(m.playsMusic, isFalse);
      expect(parseOk(streamingManifest()).playsMusic, isTrue);
    });

    test('it still needs search', () {
      expectInvalid(
        streamingManifest(script: {'stream': 'stream.js'}),
        'script.search',
      );
    });
  });

  group('script map', () {
    for (final bad in ['../x.js', 'a/b.js', '', 5, null, 'noext', 'a.txt']) {
      test('refuses script.search $bad', () {
        final json = validManifest();
        (json['script']! as Map)['search'] = bad;
        expectInvalid(json, 'script.search');
      });
    }

    test('refuses a key outside [A-Za-z0-9_.-]', () {
      final json = validManifest();
      (json['script']! as Map)['a/b'] = 'x.js';
      expectInvalid(json, 'script.a/b');
    });

    test('refuses a missing required key per kind', () {
      expectInvalid(
        validManifest()..['script'] = {'search': 'a.js'},
        'script.lyrics',
      );
      expectInvalid(
        translateManifest((j) => j['script'] = {'search': 'a.js'}),
        'script.translate',
      );
      expectInvalid(
        streamingManifest(script: {'stream': 'stream.js'}),
        'script.search',
      );
    });

    test('refuses more than 50 entries', () {
      final script = {
        'search': 'search.js',
        'lyrics': 'lyrics.js',
        for (var i = 0; i < 49; i++) 'k$i': 'k$i.js',
      };
      expectInvalid(validManifest()..['script'] = script, 'script');
    });

    test('keeps a script the kind does not need', () {
      final json = validManifest();
      (json['script']! as Map)['stream'] = 'stream.js';
      expect(parseOk(json).scripts['stream'], 'stream.js');
    });
  });

  group('metadata', () {
    test('needs script.song and keeps a script it does not need', () {
      final manifest = parseOk(
        metadataManifest((j) => (j['script']! as Map)['extra'] = 'x.js'),
      );
      expect(manifest.kind, PluginKind.metadata);
      expect(manifest.hosts, ['musicbrainz.org']);
      expect(manifest.scripts.keys, ['song', 'extra']);
      expectInvalid(
        metadataManifest((j) => j['script'] = {'search': 'a.js'}),
        'script.song',
      );
    });

    test('refuses config, which can open addresses outside hosts', () {
      for (final config in [
        <String, Object?>{},
        {
          'server': {'title': 'S', 'mode': 'input', 'format': 'url'},
        },
      ]) {
        expectInvalid(metadataManifest((j) => j['config'] = config), 'config');
      }
      expect(
        parseOk(metadataManifest((j) => j['config'] = null)).config,
        isEmpty,
      );
    });

    test('refuses a wildcard host', () {
      expect(
        problemOf(
          metadataManifest(
            (j) => (j['metadata']! as Map)['hosts'] = ['*.musicbrainz.org'],
          ),
        ),
        isA<WildcardHostNotAllowed>(),
      );
    });
  });

  group('regexp', () {
    test('is optional', () {
      expect(parseOk(validManifest()).regexp, isNull);
    });

    test('refuses a pattern that does not compile', () {
      expectInvalid(withMeta((m) => m['regexp'] = '(['), 'metadata.regexp');
    });

    test('refuses a non-string or over-long pattern', () {
      expectInvalid(withMeta((m) => m['regexp'] = 5), 'metadata.regexp');
      expectInvalid(
        withMeta((m) => m['regexp'] = 'a' * 501),
        'metadata.regexp',
      );
      expect(
        parseOk(withMeta((m) => m['regexp'] = 'a' * 500)).regexp,
        hasLength(500),
      );
    });
  });

  group('lyrics block', () {
    test('is optional on lyrics and streaming plugins with script.lyrics', () {
      expect(parseOk(validManifest()).lyrics, isNull);
      expect(parseOk(validManifest()..['lyrics'] = null).lyrics, isNull);
      expect(
        parseOk(
          streamingManifest(
            script: {
              'search': 'search.js',
              'stream': 'stream.js',
              'lyrics': 'lyrics.js',
            },
          ),
        ).lyrics,
        isNull,
      );
    });

    test('parses romanized flag on lyrics plugins', () {
      expect(
        parseOk(validManifest()..['lyrics'] = {'romanized': true})
            .lyrics
            ?.romanized,
        isTrue,
      );
      expect(
        parseOk(validManifest()..['lyrics'] = {'romanized': false})
            .lyrics
            ?.romanized,
        isFalse,
      );
      expect(
        parseOk(validManifest()..['lyrics'] = <String, Object?>{})
            .lyrics
            ?.romanized,
        isFalse,
      );
      expect(
        parseOk(validManifest()..['lyrics'] = {'romanized': true, 'extra': 1})
            .lyrics
            ?.romanized,
        isTrue,
      );
    });

    test('parses romanized flag on streaming plugins with script.lyrics', () {
      final json = streamingManifest(
        script: {
          'search': 'search.js',
          'stream': 'stream.js',
          'lyrics': 'lyrics.js',
        },
      )..['lyrics'] = {'romanized': true};
      expect(parseOk(json).lyrics?.romanized, isTrue);
    });

    test(
      'parses the wordTimed flag; missing is false; a number is refused',
      () {
        bool? flag(Object block) =>
            parseOk(validManifest()..['lyrics'] = block).lyrics?.wordTimed;
        expect(flag({'wordTimed': true}), isTrue);
        expect(flag({'romanized': true}), isFalse);
        expectInvalid(
          validManifest()..['lyrics'] = {'wordTimed': 1},
          'lyrics.wordTimed',
        );
      },
    );

    test('parses the synced flag; missing is false, also next to wordTimed; '
        'a number is refused', () {
      bool? flag(Object block) =>
          parseOk(validManifest()..['lyrics'] = block).lyrics?.synced;
      expect(flag({'synced': true}), isTrue);
      expect(flag({'wordTimed': true}), isFalse);
      expectInvalid(
        validManifest()..['lyrics'] = {'synced': 1},
        'lyrics.synced',
      );
    });

    test('refuses lyrics block on streaming without script.lyrics', () {
      final json = streamingManifest()..['lyrics'] = {'romanized': true};
      expectInvalid(json, 'lyrics');
    });

    test('refuses lyrics block on translate, ai-translate, and ai-chat', () {
      expectInvalid(
        translateManifest((j) => j['lyrics'] = {'romanized': true}),
        'lyrics',
      );
      expectInvalid(aiManifest()..['lyrics'] = {'romanized': true}, 'lyrics');
      expectInvalid(
        chatManifest((j) => j['lyrics'] = {'romanized': true}),
        'lyrics',
      );
    });

    test('refuses non-object lyrics block and non-bool romanized', () {
      for (final bad in [true, 'yes', 1, <Object>[]]) {
        expectInvalid(validManifest()..['lyrics'] = bad, 'lyrics');
      }
      for (final bad in ['true', 1, <Object>[], <String, Object?>{}]) {
        expectInvalid(
          validManifest()..['lyrics'] = {'romanized': bad},
          'lyrics.romanized',
        );
      }
    });
  });
}
