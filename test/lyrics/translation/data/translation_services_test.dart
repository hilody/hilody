import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/translation/translation_services.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';

import '../../../plugins/data/install_test_support.dart';
import '../../../plugins/domain/plugin_test_support.dart';
import '../../../plugins/fixtures/zip_builders.dart';

const _js = 'function execute(input) { return []; }';

Map<String, Object?> _manifest({required bool romanize}) =>
    translateManifest((json) {
      (json['metadata']! as Map)['usesAi'] = true;
      Map<String, Object?> select(String title) => {
        'title': title,
        'mode': 'select',
        'custom': true,
        'required': true,
        'options': [
          {'value': 'm1', 'title': 'M1'},
        ],
        'default': 'm1',
      };
      json['config'] = {
        'model': select('Model'),
        'style': select('Style'),
        'customInstruction': {'title': 'Note', 'mode': 'input'},
      };
      if (romanize) {
        json['script'] = {
          'translate.lines': 'translate.js',
          'romanize.lines': 'romanize.js',
        };
        json['romanize'] = {
          'languages': ['ja'],
          'maxLines': 30,
        };
      }
    });

void main() {
  late InstallHarness h;
  final id = fileInstallId('Gemini Translate', '');

  setUp(() => h = InstallHarness());
  tearDown(() => h.dispose());

  Future<void> install({required bool romanize}) async {
    final held = await h.prepareFile(
      validZip(
        manifest: _manifest(romanize: romanize),
        extra: {'src/translate.js': _js, 'src/romanize.js': _js},
      ),
    );
    expect(await h.actions.installer.install(held.token), isA<Installed>());
  }

  PluginTranslationServices services({bool reading = true}) =>
      PluginTranslationServices(
        rows: h.rows,
        config: h.config,
        reading: reading,
      );

  test(
    'reading takes the romanize block and stores only version and model',
    () async {
      await install(romanize: true);
      final snap = (await services().snapshot(id))!;
      expect(snap.spec.languages, ['ja']);
      expect(snap.spec.maxLines, 30);
      expect(jsonDecode(snap.settingsJson), {
        'pluginVersion': 1,
        'model': 'm1',
      });

      final translation = (await services(reading: false).snapshot(id))!;
      expect(translation.spec.maxLines, 60);
      expect(jsonDecode(translation.settingsJson) as Map, contains('style'));
    },
  );

  test(
    'a plugin without the block is gone for reading, not an error',
    () async {
      await install(romanize: false);
      expect(await services().snapshot(id), isNull);
      expect(await services(reading: false).snapshot(id), isNotNull);
    },
  );
}
