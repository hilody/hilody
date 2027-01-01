import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/translation/romanize_script.dart';
import 'package:hilody/src/lyrics/data/translation/translate_runner.dart';
import 'package:hilody/src/lyrics/data/translation/translation_cache_store.dart';
import 'package:hilody/src/lyrics/data/translation/translation_job_types.dart';
import 'package:hilody/src/lyrics/data/translation/translation_jobs.dart';
import 'package:hilody/src/lyrics/data/translation/translation_services.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_failure.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/run/plugin_engine.dart';

import '../../../plugins/data/install_test_support.dart';
import '../../../plugins/domain/plugin_test_support.dart';
import '../../../plugins/run/support/fake_plugin_engine.dart';
import '../../../plugins/run/support/runner_support.dart';
import '../../../support/async_settle.dart';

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
  var holdAll = false;
  var holdFirst = true;

  setUp(() async {
    on = true;
    holdAll = false;
    holdFirst = true;
    running = [];
    h = InstallHarness();
    r = RunnerHarness(
      h,
      slots: 1,
      engine: FakePluginEngine((_, _) {
        final done = Completer<EngineResult>();
        running.add(done);
        // Only the first run is answered by hand; a run nobody expects ends
        // at once, so it is counted and never hangs the test.
        if ((running.length > 1 || !holdFirst) && !holdAll) {
          done.complete(FakePluginEngine.okResult('[{"text":"T:a"}]'));
        }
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
      mayRun: (_, _) => on,
      now: () => 1,
      onChange: () {},
    );
  });
  tearDown(() async {
    jobs.dispose();
    r.dispose();
    await h.dispose();
  });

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
        runRequest(installId: id, script: 'translate.lines'),
      );
      await until(() => running.length == 1);
      jobs.request(key, const JobRequest(lines: ['a']), view);
      await until(() => r.admission.waiting == 1);
      drop();
      answer();
      await blocker;
      await jobs.whenIdle();
      expect(r.admission.inUse, 0);
      expect(running, hasLength(1));
      expect(await row(), isNull);
      expect(jobs.statuses, isEmpty);
    });
  }

  for (final (name, wanted) in <(String, bool Function())>[
    ('says no', () => false),
    ('throws', () => throw StateError('gone')),
  ]) {
    test('a stillWanted that $name gives the slot back', () async {
      holdAll = true;
      await r.runner.run(
        runRequest(
          installId: id,
          script: 'translate.lines',
          stillWanted: wanted,
        ),
      );
      expect(r.admission.inUse, 0);
      expect(running, isEmpty);
      final next = r.runner.run(
        runRequest(installId: id, script: 'translate.lines'),
      );
      await until(() => running.length == 1);
      answer();
      await next;
    });
  }

  for (final (name, languages) in <(String, List<String>?)>[
    ('kept: the new version runs', ['ja']),
    ('dropped: nothing is sent', null),
    ('without the language: nothing is sent', ['ko']),
  ]) {
    test('an update while the run waits for a slot, romanize $name', () async {
      final keeps = languages?.contains('ja') ?? false;
      Map<String, Object?> manifest(int version, List<String>? romanize) =>
          translateManifest((json) {
            final meta = json['metadata']! as Map;
            meta['name'] = 'Reader';
            meta['usesAi'] = true;
            meta['version'] = version;
            json['script'] = {
              'translate.lines': 'translate.js',
              'romanize.lines': 'romanize.js',
            };
            if (romanize != null) {
              json['romanize'] = {'languages': romanize};
            }
            json['config'] = {
              for (final key in ['model', 'style'])
                key: {
                  'title': key,
                  'mode': 'select',
                  'custom': true,
                  'required': true,
                  'options': [
                    {'value': 'm', 'title': 'M'},
                  ],
                  'default': 'm',
                },
              'customInstruction': {'title': 'Note', 'mode': 'input'},
            };
          });
      const scripts = {
        'src/translate.js': 'function execute(i) { return []; }',
        'src/romanize.js': 'function execute(i) { return []; }',
      };
      await r.install(manifest: manifest(1, ['ja']), extra: scripts);
      final reader = fileInstallId('Reader', '');
      final readerKey = (hash: 'h', installId: reader, target: 'ja');
      final reading = TranslationJobs(
        runner: TranslateRunner(
          r.runner,
          r.pauses,
          script: const RomanizeScript(),
        ),
        cache: store,
        services: PluginTranslationServices(
          rows: h.rows,
          config: h.config,
          reading: true,
        ),
        mayRun: (_, _) => true,
        now: () => 1,
        onChange: () {},
      );
      addTearDown(reading.dispose);
      final blocker = r.runner.run(
        runRequest(installId: id, script: 'translate.lines'),
      );
      await until(() => running.length == 1);
      reading.request(readerKey, const JobRequest(lines: ['夜']), view);
      await until(() => r.admission.waiting == 1);
      await r.install(manifest: manifest(2, languages), extra: scripts);
      answer();
      await blocker;
      await reading.whenIdle();
      expect(running, hasLength(keeps ? 2 : 1));
      expect(r.admission.inUse, 0);
      if (!keeps) {
        expect(
          reading.statuses[readerKey],
          languages == null
              ? const JobFailed(TranslationFailure.pluginGone())
              : const JobFailed(
                  TranslationFailure.unsupportedLanguage('ja'),
                  version: 2,
                ),
        );
      }
    });
  }

  test('a reinstall while the run waits for a slot: nothing is sent', () async {
    final blocker = r.runner.run(
      runRequest(installId: id, script: 'translate.lines'),
    );
    await until(() => running.length == 1);
    final chosen = (await h.rows.byId(id))!.installedAt;
    jobs.request(key, JobRequest(lines: ['a'], installedAt: chosen), view);
    await until(() => r.admission.waiting == 1);
    await h.rows.remove(id);
    await r.install(
      manifest: translateManifest(),
      extra: {'src/translate.js': 'function execute(i) { return []; }'},
    );
    expect((await h.rows.byId(id))!.installedAt, isNot(chosen));
    answer();
    await blocker;
    await jobs.whenIdle();
    expect(running, hasLength(1));
    expect(r.admission.inUse, 0);
  });

  test('a translate plugin with a romanize script never runs it', () async {
    holdFirst = false;
    await r.install(
      manifest: translateManifest((json) {
        // Only the old form can hold a romanize script without an AI.
        (json['metadata']! as Map)
          ..['name'] = 'Plain'
          ..['type'] = 'translate';
        json['script'] = {
          'translate': 'translate.js',
          'romanize': 'romanize.js',
        };
      }),
      extra: {
        'src/translate.js': 'function execute(i) { return []; }',
        'src/romanize.js': 'function execute(i) { return []; }',
      },
    );
    final result =
        await TranslateRunner(
          r.runner,
          r.pauses,
          script: const RomanizeScript(),
        ).runChunk(
          installId: fileInstallId('Plain', ''),
          lines: ['夜'],
          to: 'ja',
          timeout: const Duration(seconds: 30),
        );
    expect(
      (result as ChunkFailed).failure,
      const TranslationFailure.pluginGone(),
    );
    expect(r.engine.beginCalls, 0);
  });

  test(
    'a view that leaves after the run started still gets it saved',
    () async {
      jobs.request(key, const JobRequest(lines: ['a']), view);
      await until(() => running.length == 1);
      jobs.release(key, view);
      answer();
      await jobs.whenIdle();
      expect((await row())!.lines, {'a': 'T:a'});
    },
  );
}
