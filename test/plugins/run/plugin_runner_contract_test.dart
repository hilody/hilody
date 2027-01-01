import 'package:flutter_test/flutter_test.dart';

import '../data/install_test_support.dart';
import '../domain/plugin_test_support.dart';
import 'support/runner_support.dart';

Map<String, Object?> _lyrics({required bool oldForm}) => {
  'metadata': {
    'apiVersion': 1,
    if (oldForm) 'type': 'lyrics',
    'name': 'Demo',
    'author': 'someone',
    'version': 1,
  },
  'script': oldForm
      ? {'search': 'search.js', 'lyrics': 'lyrics.js'}
      : {'lyrics.search': 'search.js', 'lyrics.get': 'lyrics.js'},
};

void main() {
  late InstallHarness h;
  late RunnerHarness r;

  Future<void> install({required bool oldForm}) async {
    h = InstallHarness();
    r = RunnerHarness(h);
    await r.install(manifest: _lyrics(oldForm: oldForm));
  }

  tearDown(() async {
    r.dispose();
    await h.dispose();
  });

  Future<void> getTwice() async {
    for (var i = 0; i < 2; i++) {
      await r.runner.run(
        runRequest(script: 'lyrics.get', input: const {'id': 'x1'}),
      );
    }
  }

  test('a package gets {id} and keeps one cache space over runs', () async {
    await install(oldForm: false);
    await getTwice();
    final [first, second] = r.engine.requests;
    expect(first.inputJson, '{"id":"x1"}');
    expect(first.cacheKey, isNotNull);
    expect(second.cacheKey, first.cacheKey);
  });

  test('an old form gets the bare id and no cache', () async {
    await install(oldForm: true);
    await getTwice();
    final [first, _] = r.engine.requests;
    expect(first.inputJson, '"x1"');
    expect(first.cacheKey, isNull);
  });
}
