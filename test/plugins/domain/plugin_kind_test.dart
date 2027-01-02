import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';

PluginKind? _kind(List<String> scripts, {bool ai = false}) =>
    pluginKindOf(scripts, usesAi: ai);

PluginManifest _parsed(Map<String, Object?> json) =>
    switch (parseManifest(jsonEncode(json))) {
      Ok(:final value) => value,
      Err(:final error) => fail('refused: $error'),
    };

PackageProblem _problem(Map<String, Object?> json) =>
    switch (parseManifest(jsonEncode(json))) {
      Ok() => fail('accepted'),
      Err(:final error) => error.single,
    };

Map<String, Object?> _manifest(
  List<String> scripts, [
  Map<String, Object?> metadata = const {},
]) => {
  'metadata': {'apiVersion': 1, 'name': 'N', 'version': 1, ...metadata},
  'script': {for (final key in scripts) key: 's.js'},
};

/// What each one-word script of a shipped `type` is called now.
const _now = {
  'streaming': {
    'search': 'music.search',
    'stream': 'music.stream',
    'home': 'music.home',
    'genre': 'music.genre',
    'album': 'music.album',
    'artist': 'music.artist',
    'playlist': 'music.playlist',
    'related': 'music.related',
    'autocomplete': 'music.suggest',
    'resolve': 'music.link',
    'lyrics': 'music.lyrics',
  },
  'lyrics': {'search': 'lyrics.search', 'lyrics': 'lyrics.get'},
  'metadata': {'song': 'info.search'},
  'translate': {'translate': 'translate.lines'},
  'ai-translate': {
    'translate': 'translate.lines',
    'romanize': 'romanize.lines',
  },
  'ai-chat': {'chat': 'chat.reply'},
};

void main() {
  group('the web role', () {
    test('a package with only web.search is a web plugin', () {
      expect(_kind(['web.search']), PluginKind.web);
    });

    test('an unknown web verb, or web with usesAi, is refused', () {
      expect(_kind(['web.foo']), isNull);
      expect(_kind(['web.search'], ai: true), isNull);
    });

    test('web next to another role leaves that role\'s kind', () {
      expect(_kind(['chat.reply', 'web.search']), PluginKind.aiChat);
      expect(_kind(['music.search', 'web.search']), PluginKind.streaming);
      expect(
        _kind(['translate.lines', 'romanize.lines', 'web.search'], ai: true),
        PluginKind.aiTranslate,
      );
    });
  });

  test('one known role gives its kind, with and without an AI', () {
    expect(_kind(['music.search']), PluginKind.streaming);
    expect(_kind(['lyrics.search', 'lyrics.get']), PluginKind.lyrics);
    expect(_kind(['info.search']), PluginKind.metadata);
    expect(_kind(['translate.lines']), PluginKind.translate);
    expect(_kind(['translate.lines'], ai: true), PluginKind.aiTranslate);
    expect(
      _kind(['translate.lines', 'romanize.lines'], ai: true),
      PluginKind.aiTranslate,
    );
    expect(_kind(['chat.reply']), PluginKind.aiChat);
    expect(_kind(['chat.reply'], ai: true), PluginKind.aiChat);
  });

  test('every other set of roles needs a newer app', () {
    expect(_kind(['music.search', 'lyrics.get']), isNull);
    expect(_kind(['music.search'], ai: true), isNull);
    expect(_kind(['lyrics.get'], ai: true), isNull);
    expect(_kind(['info.search'], ai: true), isNull);
    expect(_kind(['translate.lines', 'romanize.lines']), isNull);
    expect(_kind(['romanize.lines'], ai: true), isNull);
    expect(_kind(['chat.reply', 'music.search']), isNull);
  });

  test('unknown roles, unknown verbs and own names give no role', () {
    expect(
      _kind(['music.search', 'tool.x', 'lyrics.someday', 'tab']),
      PluginKind.streaming,
    );
    for (final scripts in [
      ['tool.x'],
      ['music.serach'],
      ['tab', 'search'],
    ]) {
      expect(_kind(scripts), isNull, reason: '$scripts');
    }
  });

  test('a known role beside an unknown one installs', () {
    final manifest = _parsed(_manifest(['music.search', 'tool.x', 'tab']));
    expect(manifest.kind, PluginKind.streaming);
    expect(manifest.scripts.keys, ['music.search', 'tool.x', 'tab']);
    expect(manifest.oldForm, isFalse);
  });

  test('only unknown roles need a newer app, no dotted name is broken', () {
    expect(_problem(_manifest(['tool.x'])), isA<UnsupportedKind>());
    final broken = _problem(_manifest(['tab']));
    expect(broken, isA<InvalidManifest>());
    expect(broken.detail, 'script');
  });

  test('a role needs its scripts', () {
    expect(_problem(_manifest(['music.stream'])).detail, 'script.music.search');
    expect(_problem(_manifest(['lyrics.search'])).detail, 'script.lyrics.get');
  });

  test('a feature this app does not know is read before every other field', () {
    final json = <String, Object?>{
      'metadata': {
        'apiVersion': 1,
        'features': ['x'],
      },
      'script': {'tool.x': 's.js'},
      'config': {
        'a': {'mode': 'new'},
      },
    };
    expect(_problem(json), isA<NeedsNewerApp>());
    expect(
      _parsed(_manifest(['music.search'], {'features': <String>[]})).kind,
      PluginKind.streaming,
    );
    for (final bad in <Object>[
      'x',
      List.filled(9, 'x'),
      ['x' * 41],
      [''],
      [1],
    ]) {
      expect(
        _problem(_manifest(['music.search'], {'features': bad})).detail,
        'metadata.features',
        reason: '$bad',
      );
    }
  });

  test('a chat is AI whether or not it says so', () {
    final manifest = _parsed({
      ..._manifest(['chat.reply']),
      'chat': <String, Object?>{},
      'config': {
        'model': {
          'title': 'M',
          'mode': 'select',
          'options': [
            {'value': 'a', 'title': 'A'},
          ],
        },
      },
    });
    expect(manifest.usesAi, isTrue);
    expect(
      _problem(_manifest(['music.search'], {'usesAi': 'no'})).detail,
      'metadata.usesAi',
    );
  });

  test('every shipped old manifest reads like its rewrite in new names', () {
    final files = Directory('test/plugins/fixtures/manifests')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'));
    expect(files, isNotEmpty);
    for (final file in files) {
      final old = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      final metadata = old['metadata']! as Map<String, Object?>;
      final type = metadata['type']! as String;
      final names = _now[type]!;
      final rewritten = {
        ...old,
        'metadata': {...metadata, if (type.startsWith('ai-')) 'usesAi': true}
          ..remove('type'),
        'script': {
          for (final e in (old['script']! as Map<String, Object?>).entries)
            names[e.key] ?? e.key: e.value,
        },
      };
      final before = _parsed(old);
      final after = _parsed(rewritten);
      expect(before.kind, after.kind, reason: file.path);
      expect(before.scripts, after.scripts, reason: file.path);
      expect(before.usesAi, after.usesAi, reason: file.path);
      expect(before.oldForm, isTrue, reason: file.path);
      expect(after.oldForm, isFalse, reason: file.path);
    }
  });

  test('a kind that never had an old form is refused, not a crash', () {
    for (final script in ['search', 'web.find']) {
      final result = parseManifest(
        jsonEncode({
          'metadata': {
            'apiVersion': 1,
            'type': 'web',
            'name': 'N',
            'version': 1,
          },
          'script': {script: 's.js'},
        }),
      );
      expect(
        result,
        isA<Err<PluginManifest, List<PackageProblem>>>(),
        reason: script,
      );
    }
  });

  test('an old form keeps its own names and reads no usesAi', () {
    final manifest = _parsed({
      'metadata': {
        'apiVersion': 1,
        'type': 'streaming',
        'name': 'N',
        'version': 1,
        'usesAi': true,
      },
      'script': {'search': 's.js', 'tab': 't.js'},
    });
    expect(manifest.scripts.keys, ['music.search', 'tab']);
    expect(manifest.usesAi, isFalse);
  });
}
