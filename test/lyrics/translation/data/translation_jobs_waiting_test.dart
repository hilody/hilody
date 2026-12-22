import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/translation/translate_runner.dart';
import 'package:hilody/src/lyrics/data/translation/translation_cache_store.dart';
import 'package:hilody/src/lyrics/data/translation/translation_job_types.dart';
import 'package:hilody/src/lyrics/data/translation/translation_jobs.dart';
import 'package:hilody/src/lyrics/data/translation/translation_services.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/run/plugin_engine.dart';

import '../../../plugins/data/install_test_support.dart';
import '../../../plugins/domain/plugin_test_support.dart';
import '../../../plugins/run/support/fake_plugin_engine.dart';
import '../../../plugins/run/support/runner_support.dart';

/// A job whose run is still waiting for a runtime slot, against the real
/// runner.
void main() {
  final id = fileInstallId('Gemini Translate', '');
  final key = (hash: 'h', installId: id, target: 'vi');
  final view = Object();

  late InstallHarness h;
  late RunnerHarness r;
  late TranslationCacheStore store;
  late TranslationJobs jobs;
  late List<Completer<EngineResult>> running;
  var on = true;

  setUp(() async {
    on = true;
    running = [];
    h = InstallHarness();
    r = RunnerHarness(
      h,
      slots: 1,
      engine: FakePluginEngine((_, _) {
        final done = Completer<EngineResult>();
        running.add(done);
        return done.future;
      }),
    );
    await r.install(
      manifest: translateManifest(),
      extra: {'src/translate.js': 'function execute(i) { return []; }'},
    );
    store = TranslationCacheStore(h.db);
    jobs = TranslationJobs(
      runner: TranslateRunner(r.runner, r.pauses),
      cache: store,
      services: PluginTranslationServices(rows: h.rows, config: h.config),
      mayRun: (_) => on,
      now: () => 1,
      onChange: () {},
    );
  });
  tearDown(() async {
    jobs.dispose();
    r.dispose();
    await h.dispose();
  });

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 200));

  void answer() =>
      running.last.complete(FakePluginEngine.okResult('[{"text":"T:a"}]'));

  Future<TranslationCacheRow?> row() =>
      store.lookup((contentHash: 'h', installId: id, targetLang: 'vi'));

  for (final (name, drop) in [
    ('the last view leaves', () => jobs.release(key, view)),
    ('translation is switched off', () => on = false),
  ]) {
    test('$name while the run waits for a slot: nothing is sent', () async {
      final blocker = r.runner.run(
        runRequest(installId: id, script: 'translate'),
      );
      await settle();
      jobs.request(key, const JobRequest(lines: ['a']), view);
      await settle();
      expect(running, hasLength(1));
      drop();
      answer();
      await blocker;
      await jobs.whenIdle();
      expect(running, hasLength(1));
      expect(await row(), isNull);
      expect(jobs.statuses, isEmpty);
    });
  }

  test(
    'a view that leaves after the run started still gets it saved',
    () async {
      jobs.request(key, const JobRequest(lines: ['a']), view);
      await settle();
      expect(running, hasLength(1));
      jobs.release(key, view);
      answer();
      await jobs.whenIdle();
      expect((await row())!.lines, {'a': 'T:a'});
    },
  );
}
