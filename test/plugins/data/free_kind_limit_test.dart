import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/free_rule.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';

import '../domain/chat_test_support.dart';
import '../domain/plugin_test_support.dart';
import '../fixtures/zip_builders.dart';
import 'install_test_support.dart';

const _limits = {
  FreeSlot.music: freeStreamingLimit,
  FreeSlot.lyrics: 3,
  FreeSlot.translation: 3,
  FreeSlot.metadata: 2,
  FreeSlot.aiChat: 2,
};

const _repoUrl = 'https://repo.example.com/plugins.json';

typedef _Make = Map<String, Object?> Function();

Uint8List _zip(_Make make, String name, [int version = 1]) {
  final json = make();
  json['metadata'] = {
    ...(json['metadata']! as Map<String, Object?>),
    'name': name,
    'version': version,
  };
  return validZip(
    manifest: json,
    extra: {
      for (final file in ['translate', 'song', 'chat', 'stream'])
        'src/$file.js': 'x',
    },
  );
}

/// A license service that cannot answer.
class _BrokenLicenseHarness extends InstallHarness {
  _BrokenLicenseHarness() : super(limits: _limits);

  @override
  bool get unlocked => throw StateError('no license');
}

void main() {
  late InstallHarness h;
  setUp(() => h = InstallHarness(limits: _limits));
  tearDown(() => h.dispose());

  Future<InstallResult> install(_Make make, String name, [int v = 1]) async {
    final held = await h.prepareFile(_zip(make, name, v), '$name.zip');
    return h.actions.installer.install(held.token);
  }

  void refused(InstallResult result) => expect(
    result,
    isA<InstallRefused>().having(
      (r) => r.failure,
      'failure',
      InstallFailure.proRequired,
    ),
  );

  final kinds = <String, (_Make, int)>{
    'lyrics': (validManifest, 3),
    'translate': (translateManifest, 3),
    'ai-translate': (aiManifest, 3),
    'metadata': (metadataManifest, 2),
    'ai-chat': (chatManifest, 2),
  };
  for (final MapEntry(key: kind, value: (make, limit)) in kinds.entries) {
    test('$kind: $limit install, one more needs Pro', () async {
      for (var i = 0; i < limit; i++) {
        expect(await install(make, 'P$i'), isA<Installed>());
      }
      refused(await install(make, 'More'));
      h.unlocked = true;
      expect(await install(make, 'More'), isA<Installed>());
    });
  }

  test('the two translation kinds share one slot', () async {
    await install(translateManifest, 'One');
    await install(translateManifest, 'Two');
    await install(aiManifest, 'Three');

    refused(await install(translateManifest, 'Four'));
    refused(await install(aiManifest, 'Five'));
    // Another kind has its own count.
    expect(await install(validManifest, 'Lyrics'), isA<Installed>());
  });

  test('a full translation slot still takes an update to the other '
      'translation kind', () async {
    for (final name in ['One', 'Two', 'Three']) {
      await install(translateManifest, name);
    }
    final result = await install(aiManifest, 'Three', 2);
    expect((result as Installed).outcome, InstallOutcome.updated);
  });

  test('past the limit every installed plugin updates, repairs and restores; '
      'a new one waits until the count is under it', () async {
    final slugs = ['a', 'b', 'c', 'd', 'e'];
    Map<String, Map<String, Object?>> entries(int version) => {
      for (final slug in slugs) slug: {'version': version},
    };
    final repo = await h.addRepo(entries(3));
    h.unlocked = true;
    final ids = [for (final slug in slugs) await h.installFromRepo(repo, slug)];
    h.unlocked = false;

    await h.setCatalog(repo, entries(4));
    for (final slug in slugs) {
      h.zips['https://cdn.example.com/$slug/plugin.zip'] = InstallHarness.zipOf(
        version: 4,
      );
    }
    Future<void> lose(String id) async {
      final row = (await h.rows.liveById(id))!;
      await h.files.deleteFolder(id, row.packageDir!);
    }

    for (final id in ids) {
      expect(await h.actions.updater.update(id), isA<Installed>());
      await lose(id);
      expect(await h.actions.repairer.repair(id), isA<Installed>());
      await lose(id);
    }
    final restored = await h.actions.restorer.restoreMissing();
    expect(restored, hasLength(5));
    expect(restored.map((o) => o.result), everyElement(isA<Installed>()));

    refused(await install(validManifest, 'New'));
    await h.actions.remover.remove(ids[0]);
    refused(await install(validManifest, 'New'));
    await h.actions.remover.remove(ids[1]);
    await h.actions.remover.remove(ids[2]);
    expect(await install(validManifest, 'New'), isA<Installed>());
  });

  test('a license that cannot be read stops only a new plugin of a full '
      'kind', () async {
    final broken = _BrokenLicenseHarness();
    addTearDown(broken.dispose);
    Future<InstallResult> add(String name, [int version = 1]) async {
      final zip = _zip(validManifest, name, version);
      final held = await broken.prepareFile(zip, '$name.zip');
      return broken.actions.installer.install(held.token);
    }

    for (final name in ['One', 'Two', 'Three']) {
      expect(await add(name), isA<Installed>());
    }
    expect(await add('Three', 2), isA<Installed>());
    expect(
      (await add('Four') as InstallRefused).failure,
      InstallFailure.unexpected,
    );
  });

  test('a removed plugin takes no slot and comes back only while one is '
      'free', () async {
    for (final name in ['One', 'Two', 'Three']) {
      await install(validManifest, name);
    }
    final one = fileInstallId('One', 'someone');
    await h.actions.remover.remove(one);
    expect(await install(validManifest, 'One'), isA<Installed>());

    await h.actions.remover.remove(one);
    expect(await install(validManifest, 'Other'), isA<Installed>());
    refused(await install(validManifest, 'One'));
  });

  test('two packages racing for the last slot: exactly one wins', () async {
    await install(validManifest, 'One');
    await install(validManifest, 'Two');
    final a = await h.prepareFile(_zip(validManifest, 'Three'), 'three.zip');
    final b = await h.prepareFile(_zip(validManifest, 'Four'), 'four.zip');

    final results = await Future.wait([
      h.actions.installer.install(a.token),
      h.actions.installer.install(b.token),
    ]);

    expect(results.whereType<Installed>(), hasLength(1));
    refused(results.whereType<InstallRefused>().single);
    expect(await h.rows.live(), hasLength(3));
  });

  test('a repository and a file are refused alike', () async {
    final repo = await h.addRepo({'a': {}, 'b': {}, 'c': {}, 'd': {}});
    for (final slug in ['a', 'b', 'c']) {
      await h.installFromRepo(repo, slug);
    }
    final HeldPackage held = await h.prepareRepo(repo, 'd');
    expect(held.installId, repoInstallId(_repoUrl, 'd'));

    refused(await h.actions.installer.install(held.token));
    refused(await install(validManifest, 'File'));
  });

  test('view-only sources install at any count', () async {
    Map<String, Object?> source() =>
        streamingManifest(script: {'music.search': 'search.js'});
    // The music slots are full, so a view-only source that counted would fail.
    await install(streamingManifest, 'S1');
    await install(streamingManifest, 'S2');
    for (var i = 0; i < 4; i++) {
      expect(await install(source, 'View$i'), isA<Installed>());
    }
    expect((await h.rows.live()).where((r) => r.isViewOnly), hasLength(4));
  });

  test(
    'with the shipped limits only a third music source is refused',
    () async {
      final shipped = InstallHarness();
      addTearDown(shipped.dispose);
      Future<InstallResult> add(_Make make, String name) async {
        final held = await shipped.prepareFile(_zip(make, name), '$name.zip');
        return shipped.actions.installer.install(held.token);
      }

      for (final MapEntry(key: kind, value: (make, _)) in kinds.entries) {
        for (var i = 0; i < 5; i++) {
          expect(await add(make, '$kind$i'), isA<Installed>());
        }
      }
      expect(await add(streamingManifest, 'S1'), isA<Installed>());
      expect(await add(streamingManifest, 'S2'), isA<Installed>());
      refused(await add(streamingManifest, 'S3'));
    },
  );
}
