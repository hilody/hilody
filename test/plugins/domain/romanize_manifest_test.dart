import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';

import 'plugin_test_support.dart';

/// An `ai-translate` manifest with a `romanize` script and block.
Map<String, Object?> _manifest({
  bool ai = true,
  Object? romanize = const {
    'languages': ['ja', 'ko'],
    'ruby': true,
    'maxLines': 30,
    'maxChars': 1500,
    'timeoutSec': 90,
  },
  bool script = true,
}) => translateManifest((json) {
  (json['metadata']! as Map)['usesAi'] = ai;
  json['script'] = {
    'translate.lines': 'translate.js',
    if (script) 'romanize.lines': 'romanize.js',
  };
  if (romanize != null) json['romanize'] = romanize;
  Map<String, Object?> select(String title) => {
    'title': title,
    'mode': 'select',
    'custom': true,
    'required': true,
  };
  json['config'] = {
    'model': select('Model'),
    'style': select('Style'),
    'customInstruction': {'title': 'Note', 'mode': 'input'},
  };
});

PluginManifest _ok(Map<String, Object?> json) =>
    switch (parseManifest(jsonEncode(json))) {
      Ok(:final value) => value,
      Err(:final error) => fail('${error.single} ${error.single.detail}'),
    };

String _refused(Map<String, Object?> json) =>
    switch (parseManifest(jsonEncode(json))) {
      Ok() => fail('accepted'),
      Err(:final error) => (error.single as InvalidManifest).detail,
    };

void main() {
  test('reads the romanize block', () {
    final spec = _ok(_manifest()).romanize!;
    expect(spec.languages, ['ja', 'ko']);
    expect((spec.maxLines, spec.maxChars, spec.timeoutSec), (30, 1500, 90));
  });

  test('an ai-translate plugin without the block still installs', () {
    expect(_ok(_manifest(romanize: null)).romanize, isNull);
    expect(_ok(_manifest(romanize: null, script: false)).romanize, isNull);
  });

  test('a block without its script is refused', () {
    expect(_refused(_manifest(script: false)), 'script.romanize.lines');
  });

  test('another kind may not declare the block', () {
    expect(_refused(_manifest(ai: false, script: false)), 'romanize');
  });

  test('unknown languages are dropped, none left is refused', () {
    final mixed = _manifest(
      romanize: {
        'languages': ['vi', 'zh', 'yue'],
      },
    );
    expect(_ok(mixed).romanize!.languages, ['zh']);
    final none = _manifest(
      romanize: {
        'languages': ['vi', 'th'],
      },
    );
    expect(_refused(none), 'romanize.languages');
  });

  test('ruby must be a bool and errors name the romanize block', () {
    Map<String, Object?> with_(String key, Object value) => _manifest(
      romanize: {
        'languages': ['ja'],
        key: value,
      },
    );
    expect(_refused(with_('ruby', 1)), 'romanize.ruby');
    expect(_refused(with_('maxLines', 9)), 'romanize.maxLines');
    expect(_refused(with_('maxChars', 999)), 'romanize.maxChars');
    expect(_refused(with_('timeoutSec', 0)), 'romanize.timeoutSec');
    expect(_refused(_manifest(romanize: 'ja')), 'romanize');
  });
}
