import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';

import '../domain/plugin_test_support.dart';
import '../fixtures/zip_builders.dart';
import 'install_test_support.dart';
import 'services_test_support.dart';

const _repoUrl = 'https://repo.example.com/plugins.json';
String _zipOf(String slug) => 'https://cdn.example.com/$slug/plugin.zip';

void main() {
  late InstallHarness h;
  late int repo;
  setUp(() async {
    h = InstallHarness();
    repo = await h.addRepo({'a': {}, 'b': {}, 'c': {}, 'd': {}});
    for (final slug in ['a', 'b', 'c', 'd']) {
      // Each slug is its own plugin with its own name: the id comes from the
      // source, so one zip serves all.
      await h.installFromRepo(repo, slug);
    }
  });
  tearDown(() => h.dispose());

  UpdateOutcome outcome(UpdateAllState s, String slug) => s.outcomes.firstWhere(
    (o) => o.installId == repoInstallId(_repoUrl, slug),
  );

  test(
    'updates the eligible ones; new hosts run too, a failure does not stop it',
    () async {
      final newer = InstallHarness.zipOf(version: 4);
      await h.setCatalog(repo, {
        'a': {'version': 4},
        // New hosts in the catalog: part of the run.
        'b': {
          'version': 4,
          'hosts': ['music.example.com', 'new.example.com'],
        },
        'c': {'version': 4},
        // Not newer: not part of the run.
        'd': {},
      });
      h.zips[_zipOf('a')] = newer;
      h.zips[_zipOf('b')] = InstallHarness.zipOf(
        version: 4,
        hosts: ['music.example.com', 'new.example.com'],
      );
      h.zips.remove(_zipOf('c')); // the download of c fails
      final calls = h.fetcher.calls.length;

      final first = h.actions.updateAll.run();
      final second = h.actions.updateAll.run();
      expect(identical(first, second), isTrue);
      final state = await first;

      expect(state.running, isFalse);
      expect(state.total, 3);
      expect(state.done, 3);
      expect(outcome(state, 'a').result, isA<Installed>());
      expect(outcome(state, 'b').result, isA<Installed>());
      expect(outcome(state, 'c').result, isA<InstallPrepareFailed>());
      expect(state.notUpdated.length, 1);
      final urls = [
        for (final c in h.fetcher.calls.skip(calls)) c.uri.toString(),
      ];
      expect(urls, containsAll([_zipOf('a'), _zipOf('b'), _zipOf('c')]));
      expect(h.actions.activity.snapshot.updateAll.done, 3);
    },
  );

  test('a locked streaming plugin is not downloaded by update all', () async {
    final yt = {
      'type': 'streaming',
      'hosts': ['www.youtube.com', '*.googlevideo.com'],
    };
    final zip = validZip(
      manifest: streamingManifest(),
      extra: {'src/stream.js': 'x'},
    );
    final repo2 = await h.addRepo(
      {
        'holder': {...yt, 'version': 1},
        'second': {...yt, 'version': 1},
        'other': {...yt, 'version': 1},
      },
      zip: zip,
      url: 'https://repo2.example.com/plugins.json',
    );
    h.unlocked = true;
    await h.installFromRepo(
      repo2,
      'holder',
      repoUrl: 'https://repo2.example.com/plugins.json',
    );
    await h.installFromRepo(
      repo2,
      'second',
      repoUrl: 'https://repo2.example.com/plugins.json',
    );
    await h.installFromRepo(
      repo2,
      'other',
      repoUrl: 'https://repo2.example.com/plugins.json',
    );
    h.unlocked = false;
    final newer = {...yt, 'version': 2};
    await h.setCatalog(repo2, {
      'holder': newer,
      'second': newer,
      'other': newer,
    }, url: 'https://repo2.example.com/plugins.json');
    final calls = h.fetcher.calls.length;

    await h.actions.updateAll.run();

    final urls = [
      for (final c in h.fetcher.calls.skip(calls)) c.uri.toString(),
    ];
    expect(urls, contains(_zipOf('holder')));
    expect(urls, contains(_zipOf('second')));
    expect(urls, isNot(contains(_zipOf('other'))));
  });

  test(
    'a new version that drops the AI mark waits for its own update',
    () async {
      Map<String, Object?> manifest(int version, {required bool ai}) => {
        'metadata': {
          'apiVersion': 1,
          'name': 'Translator',
          'version': version,
          if (ai) 'usesAi': true,
        },
        'script': {'translate.lines': 'translate.js'},
        'translate': {
          'languages': ['vi'],
        },
        'config': aiTuneConfig(),
      };
      Map<String, Object?> entry(int version, {required bool ai}) => {
        'type': null,
        'scripts': ['translate.lines'],
        'version': version,
        if (ai) 'usesAi': true,
      };
      const url = 'https://repo3.example.com/plugins.json';
      final repo3 = await h.addRepo(
        {'t': entry(1, ai: true)},
        zip: validZip(
          manifest: manifest(1, ai: true),
          extra: {'src/translate.js': 'x'},
        ),
        url: url,
      );
      final id = await h.installFromRepo(repo3, 't', repoUrl: url);
      await h.setCatalog(repo3, {'t': entry(2, ai: false)}, url: url);
      h.zips[_zipOf('t')] = validZip(
        manifest: manifest(2, ai: false),
        extra: {'src/translate.js': 'x'},
      );

      final state = await h.actions.updateAll.run();
      expect(state.total, 0);
      expect((await h.rows.liveById(id))!.version, 1);

      expect(await h.actions.updater.update(id), isA<Installed>());
      expect((await h.rows.liveById(id))!.version, 2);
    },
  );

  test('cancelling one download does not stop the run', () async {
    await h.setCatalog(repo, {
      'a': {'version': 4},
      'b': {'version': 4},
    });
    h.zips[_zipOf('a')] = h.zips[_zipOf('b')] = InstallHarness.zipOf(
      version: 4,
    );
    final gate = Completer<void>();
    final started = Completer<String>();
    h.fetcher.answer = (uri) async {
      if (!started.isCompleted) {
        started.complete(uri.pathSegments.first);
        await gate.future;
      }
      return served(h.zips[uri.toString()]!);
    };

    final events = <String>[];
    final run = h.actions.updateAll.run(
      onStart: (id) => events.add('start $id'),
      onDone: (id, _) => events.add('done $id'),
    );
    final first = await started.future;
    h.downloads.cancel(repoInstallId(_repoUrl, first));
    final state = await run.timeout(const Duration(seconds: 2));
    gate.complete();

    expect(state.done, 2);
    expect(events, [
      for (final o in state.outcomes) ...[
        'start ${o.installId}',
        'done ${o.installId}',
      ],
    ]);
    expect(outcome(state, first).result, isA<InstallPrepareFailed>());
    expect(outcome(state, first == 'a' ? 'b' : 'a').result, isA<Installed>());
  });

  test('an entry of a refused kind is not part of the run', () async {
    await h.setCatalog(repo, {
      'a': {'version': 4, 'type': 'streaming'},
    });

    final state = await h.actions.updateAll.run();

    expect(state.total, 0);
    expect(state.outcomes, isEmpty);
  });

  test('a run that breaks off says so and keeps what it did', () async {
    await h.setCatalog(repo, {
      'a': {'version': 4},
      'b': {'version': 4},
    });
    h.zips[_zipOf('a')] = h.zips[_zipOf('b')] = InstallHarness.zipOf(
      version: 4,
    );
    var started = 0;

    final state = await h.actions.updateAll.run(
      onStart: (_) {
        if (++started == 2) throw StateError('broken');
      },
    );

    expect(state.stopped, isTrue);
    expect(state.running, isFalse);
    expect(state.outcomes, hasLength(1));
  });

  test('nothing to update is an empty run', () async {
    final state = await h.actions.updateAll.run();
    expect(state.total, 0);
    expect(state.running, isFalse);
  });
}
