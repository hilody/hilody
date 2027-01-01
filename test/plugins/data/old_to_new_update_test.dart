import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';

import '../fixtures/zip_builders.dart';
import 'install_test_support.dart';

const _zip = 'https://cdn.example.com/a/plugin.zip';

/// A music source, written the old way or with `role.verb` names.
Map<String, Object?> _source({
  required int version,
  required bool oldForm,
  bool plays = true,
}) => {
  'metadata': {
    'apiVersion': 1,
    if (oldForm) 'type': 'streaming',
    'name': 'Tube',
    'version': version,
    'webPage': 'https://music.example.com/',
  },
  'script': {
    oldForm ? 'search' : 'music.search': 'search.js',
    if (plays) oldForm ? 'stream' : 'music.stream': 'stream.js',
  },
  'config': {
    'quality': {'title': 'Q', 'mode': 'input'},
  },
};

void main() {
  late InstallHarness h;
  setUp(() => h = InstallHarness());
  tearDown(() => h.dispose());

  Future<(int, String)> installOld() async {
    final repo = await h.addRepo(
      {
        'a': {'type': 'streaming', 'version': 1},
      },
      zip: validZip(
        manifest: _source(version: 1, oldForm: true),
        extra: {'src/stream.js': 'x'},
      ),
    );
    return (repo, await h.installFromRepo(repo, 'a'));
  }

  Future<InstallResult> update(
    int repo,
    String id, {
    required bool plays,
  }) async {
    await h.setCatalog(repo, {
      'a': {
        'type': null,
        'scripts': ['music.search', if (plays) 'music.stream'],
        'version': 2,
      },
    });
    h.zips[_zip] = validZip(
      manifest: _source(version: 2, oldForm: false, plays: plays),
      extra: {'src/stream.js': 'x'},
    );
    return h.actions.updater.update(id);
  }

  test(
    'an update to role.verb names keeps everything of the install',
    () async {
      final (repo, id) = await installOld();
      final before = (await h.rows.liveById(id))!;
      await h.config.setValue(id, 'quality', 'high');
      await h.storage.writeBack(
        id,
        '{"token":"t"}',
        expectedRev: (await h.storage.read(id)).rev,
        expectedUpdatedAt: before.updatedAt,
      );
      final stored = (await h.config.read(id)).values;
      final storage = (await h.storage.read(id)).json;

      expect(await update(repo, id, plays: true), isA<Installed>());

      final after = (await h.rows.liveById(id))!;
      expect(after.version, 2);
      expect(after.installedAt, before.installedAt);
      expect((await h.config.read(id)).values, stored);
      expect((await h.storage.read(id)).json, storage);
      // The web sign-in permission is taken back only when the site changes.
      expect(h.forgotten, isEmpty);
    },
  );

  test('a playing source of the old form cannot lose music.stream', () async {
    final (repo, id) = await installOld();
    expect(
      await update(repo, id, plays: false),
      isA<InstallRefused>().having(
        (r) => r.failure,
        'failure',
        InstallFailure.kindChange,
      ),
    );
  });

  test('searches and lyrics reads are logged with input, song info is not', () {
    bool logs(String script) => PluginRunRequest(
      installId: 'i',
      script: script,
      timeout: const Duration(seconds: 1),
    ).logInput;
    for (final script in [
      'music.search',
      'music.lyrics',
      'lyrics.search',
      'lyrics.get',
    ]) {
      expect(logs(script), isTrue, reason: script);
    }
    expect(logs('info.search'), isFalse);
    expect(logs('translate.lines'), isFalse);
  });
}
