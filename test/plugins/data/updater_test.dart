import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';

import '../domain/plugin_test_support.dart';
import '../fixtures/zip_builders.dart';
import 'install_test_support.dart';
import 'services_test_support.dart';

void main() {
  late InstallHarness h;
  setUp(() => h = InstallHarness());
  tearDown(() => h.dispose());

  InstallFailure? failureOf(InstallResult r) =>
      r is InstallRefused ? r.failure : null;

  Future<(int, String)> installedV3() async {
    final repo = await h.addRepo({'netease': {}});
    final id = await h.installFromRepo(repo, 'netease');
    return (repo, id);
  }

  test('a newer version in the catalog updates silently', () async {
    final (repo, id) = await installedV3();
    await h.setCatalog(repo, {
      'netease': {'version': 4},
    });
    h.zips['https://cdn.example.com/netease/plugin.zip'] = InstallHarness.zipOf(
      version: 4,
    );

    final result = await h.actions.updater.update(id);

    expect((result as Installed).outcome, InstallOutcome.updated);
    expect((await h.rows.liveById(id))!.version, 4);
    expect(h.actions.activity.snapshot.updating, isEmpty);
  });

  test(
    'a streaming plugin past the Free limit is not updated from its repository',
    () async {
      const url = 'https://repo2.example.com/plugins.json';
      final metadata = streamingManifest()['metadata']! as Map<String, Object?>;
      final entry = {
        'type': 'streaming',
        'hosts': metadata['hosts'],
        'version': 1,
      };
      Uint8List zipAt(int version) => validZip(
        manifest: {
          ...streamingManifest(),
          'metadata': {...metadata, 'version': version},
        },
        extra: {'src/stream.js': 'x'},
      );
      final repo = await h.addRepo(
        {'one': entry, 'two': entry, 'three': entry},
        zip: zipAt(1),
        url: url,
      );
      h.unlocked = true;
      final ids = [
        for (final slug in ['one', 'two', 'three'])
          await h.installFromRepo(repo, slug, repoUrl: url),
      ];
      h.unlocked = false;
      await h.setCatalog(repo, {
        for (final slug in ['one', 'two', 'three'])
          slug: {...entry, 'version': 2},
      }, url: url);
      for (final slug in ['one', 'two', 'three']) {
        h.zips['https://cdn.example.com/$slug/plugin.zip'] = zipAt(2);
      }

      expect(
        failureOf(await h.actions.updater.update(ids[2])),
        InstallFailure.proRequired,
      );
      expect((await h.rows.liveById(ids[2]))!.version, 1);
      for (final id in ids.take(2)) {
        final result = await h.actions.updater.update(id);
        expect((result as Installed).outcome, InstallOutcome.updated);
        expect((await h.rows.liveById(id))!.version, 2);
      }
    },
  );

  test('no newer version and a gone entry', () async {
    final (repo, id) = await installedV3();
    expect(
      failureOf(await h.actions.updater.update(id)),
      InstallFailure.noNewerVersion,
    );
    await h.setCatalog(repo, {'other': {}});
    expect(
      failureOf(await h.actions.updater.update(id)),
      InstallFailure.entryGone,
    );
  });

  test('a removed repository stops the updates', () async {
    final (repo, id) = await installedV3();
    await h.repoRows.remove(repo);
    expect(
      failureOf(await h.actions.updater.update(id)),
      InstallFailure.repoRemoved,
    );
  });

  test('new hosts in the catalog or the package are installed', () async {
    final (repo, id) = await installedV3();
    final hosts = ['music.example.com', 'new.example.com'];
    await h.setCatalog(repo, {
      'netease': {'version': 4, 'hosts': hosts},
    });
    h.zips['https://cdn.example.com/netease/plugin.zip'] = InstallHarness.zipOf(
      version: 4,
      hosts: hosts,
    );

    final result = await h.actions.updater.update(id);

    expect((result as Installed).outcome, InstallOutcome.updated);
    expect((await h.rows.liveById(id))!.version, 4);
    expect(h.tokens.length, 0);
  });

  test('an update to another site takes the web sign-in back', () async {
    final (repo, id) = await installedV3();
    Future<void> update(int version, String? webPage) async {
      await h.setCatalog(repo, {
        'netease': {'version': version},
      });
      h.zips['https://cdn.example.com/netease/plugin.zip'] =
          InstallHarness.zipOf(
            manifest: withMeta((m) {
              m['version'] = version;
              if (webPage != null) m['webPage'] = webPage;
            }),
          );
      expect(await h.actions.updater.update(id), isA<Installed>());
    }

    await update(4, 'https://a.example.com/');
    h.forgotten.clear();
    await update(5, 'https://a.example.com/other');
    expect(h.forgotten, isEmpty, reason: 'the same site');
    await update(6, 'https://b.example.com/');
    expect(h.forgotten, [id]);
  });

  test('a failed download is a typed failure and the plugin stays', () async {
    final (repo, id) = await installedV3();
    await h.setCatalog(repo, {
      'netease': {'version': 4},
    });
    h.zips.clear();
    expect(await h.actions.updater.update(id), isA<InstallPrepareFailed>());
    expect((await h.rows.liveById(id))!.version, 3);
  });

  test('two calls for one plugin share one update', () async {
    final (repo, id) = await installedV3();
    await h.setCatalog(repo, {
      'netease': {'version': 4},
    });
    h.zips['https://cdn.example.com/netease/plugin.zip'] = InstallHarness.zipOf(
      version: 4,
    );
    final a = h.actions.updater.update(id);
    final b = h.actions.updater.update(id);
    expect(identical(a, b), isTrue);
    await a;
  });

  Future<String> installedWithV4Offered() async {
    final (repo, id) = await installedV3();
    await h.setCatalog(repo, {
      'netease': {'version': 4},
    });
    h.zips['https://cdn.example.com/netease/plugin.zip'] = InstallHarness.zipOf(
      version: 4,
    );
    return id;
  }

  /// Holds the next download until the returned gate completes.
  (Future<void> started, Completer<void> gate) holdDownload() {
    final started = Completer<void>();
    final gate = Completer<void>();
    h.fetcher.answer = (uri) async {
      if (!started.isCompleted) started.complete();
      await gate.future;
      return served(h.zips[uri.toString()]!);
    };
    return (started.future, gate);
  }

  final cancelled = isA<InstallPrepareFailed>().having(
    (r) => r.failure,
    'failure',
    isA<PrepareCancelled>(),
  );

  test('a cancelled download keeps the version and can run again', () async {
    final id = await installedWithV4Offered();
    final (started, gate) = holdDownload();
    final first = h.actions.updater.update(id);
    await started;
    h.downloads.cancel(id);

    expect(h.fetcher.cancels.last!.isCancelled, isTrue);
    expect(h.downloads.running, isEmpty);
    // Asked again in the same turn: its own run, not the cancelled one.
    final second = h.actions.updater.update(id);
    expect(identical(first, second), isFalse);
    expect(await first, cancelled);
    expect(h.downloads.running.keys, [id]);
    expect(h.actions.activity.snapshot.updating, {id});
    gate.complete();
    expect(await second, isA<Installed>());
    expect((await h.rows.liveById(id))!.version, 4);
    expect(h.downloads.running, isEmpty);
    expect(h.tokens.length, 0);
  });

  test('a plugin removed while it downloads leaves no held package', () async {
    final id = await installedWithV4Offered();
    final (started, gate) = holdDownload();
    final update = h.actions.updater.update(id);
    await started;
    await h.actions.remover.remove(id);
    gate.complete();

    expect(failureOf(await update), InstallFailure.pluginGone);
    expect(h.tokens.length, 0);
  });

  test('a plugin removed during its download is not installed again', () async {
    final id = await installedWithV4Offered();
    h.fetcher.answer = (uri) async {
      // The row goes without the remover, so nothing cancels the download.
      await h.rows.remove(id);
      return served(h.zips[uri.toString()]!);
    };

    expect(
      failureOf(await h.actions.updater.update(id)),
      InstallFailure.pluginGone,
    );
    expect(await h.rows.liveById(id), isNull);
    expect(h.tokens.length, 0);
  });

  test('a cancel before the rows are read downloads nothing', () async {
    final id = await installedWithV4Offered();
    final before = h.fetcher.calls.length;
    final update = h.actions.updater.update(id);
    h.downloads.cancel(id);

    expect(await update, cancelled);
    await pumpEventQueue();
    expect(h.fetcher.calls.length, before);
    expect(h.tokens.length, 0);
  });

  test('cancelling wins over a hanging address lookup', () async {
    final id = await installedWithV4Offered();
    for (final fails in [true, false]) {
      h.guard.clear();
      final lookup = Completer<List<InternetAddress>>();
      final asked = Completer<void>();
      h.resolver = (_) {
        if (!asked.isCompleted) asked.complete();
        return lookup.future;
      };
      final update = h.actions.updater.update(id);
      await asked.future;
      h.downloads.cancel(id);

      expect(h.downloads.running, isEmpty);
      expect(await update.timeout(const Duration(seconds: 1)), cancelled);
      fails
          ? lookup.completeError(const SocketException('no network'))
          : lookup.complete([publicIp()]);
      await pumpEventQueue();
      expect(h.tokens.length, 0);
      expect((await h.rows.liveById(id))!.version, 3);
    }
  });
}
