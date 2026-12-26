import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_rules.dart';
import 'package:hilody/src/plugins/domain/skins/seekbar_skin_part.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/skins/skin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';

import '../../integration_test/support/skin_selfcheck_support.dart';

class _FakeSkinOps implements SkinOps {
  _FakeSkinOps(this._onRemove, {this.onPrepareFile, this.onInstall});

  final Future<RemoveResult> Function(String installId) _onRemove;
  final SkinPrepareOperation Function(PickedDocument doc)? onPrepareFile;
  final Future<SkinInstallResult> Function(String token)? onInstall;
  final List<String> removeCalls = [];

  @override
  SkinPrepareOperation prepareFile(PickedDocument doc) => onPrepareFile!(doc);

  @override
  Future<SkinInstallResult> install(String token) => onInstall!(token);

  @override
  Future<RemoveResult> remove(String installId) {
    removeCalls.add(installId);
    return _onRemove(installId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

HeldSkinPackage _heldSkin(String installId) => HeldSkinPackage(
  token: 'tok-$installId',
  package: SkinPackage(
    manifestBytes: Uint8List(0),
    manifestText: '{}',
    manifest: SkinManifest(
      schema: 1,
      id: installId,
      version: 1,
      name: installId,
      author: 'test',
      license: 'MIT',
      description: '',
      parts: {
        'seekbar': SkinManifestPart(
          SeekbarSkinPart(),
          const SeekbarSpec(track: WaveTrack(kind: WaveKind.bars)),
          preview: SkinPreviewPaths.empty,
        ),
      },
    ),
    assets: const {},
    previews: {'seekbar': SkinPreviewImages.empty},
    warnings: SkinWarnings.empty,
    sha256: 'a' * 64,
    size: 128,
  ),
  installId: installId,
  source: const FileSkinSource('test.zip'),
  rowGeneration: const SkinRowGeneration.absent(),
);

class _FakeStoreOps implements StoreOps {
  _FakeStoreOps(this._onRemove);

  final Future<RepoRemoveResult> Function(int repoId) _onRemove;
  final List<int> removeCalls = [];

  @override
  Future<RepoRemoveResult> remove(int repoId) {
    removeCalls.add(repoId);
    return _onRemove(repoId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SkinRow _skinRow(String installId) => SkinRow(
  installId: installId,
  id: installId,
  version: 1,
  parts: '["seekbar"]',
  manifestJson: '{}',
  packageDir: 'v1-1000',
  packageSha256: '0' * 64,
  size: 128,
  origin: 'file',
  installedAt: 1000,
  updatedAt: 1000,
);

RepoView _repoView(int id) => RepoView(
  id: id,
  name: 'Repo $id',
  url: 'http://127.0.0.1/$id/skins.json',
  pluginCount: 0,
  skinCount: 1,
);

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('hilody_skin_sc_');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  group('resolveSkinOfflineMode', () {
    test('defaults to online when neither env var nor marker file exists', () {
      expect(resolveSkinOfflineMode(tmp, environment: const {}), isFalse);
    });

    test('enables offline mode from SKIN_OFFLINE=1 env var', () {
      expect(
        resolveSkinOfflineMode(tmp, environment: const {'SKIN_OFFLINE': '1'}),
        isTrue,
      );
    });

    test(
      'enables offline mode from Android-readable skinzips/OFFLINE file',
      () {
        File('${tmp.path}/$skinOfflineMarkerName').writeAsStringSync('');
        expect(resolveSkinOfflineMode(tmp, environment: const {}), isTrue);
      },
    );
  });

  group('captureSelfcheckShot', () {
    testWidgets('fails loudly when screenshot cannot be saved', (tester) async {
      await tester.pumpWidget(const SizedBox(width: 40, height: 40));
      // A regular file where a directory is expected forces directory creation
      // / write failure.
      final blocker = File('${tmp.path}/not_a_dir')..writeAsStringSync('x');

      await expectLater(
        captureSelfcheckShot(
          tester,
          prefix: 'TEST',
          androidDirName: 'shots',
          fileName: 'fail-shot',
          shotRootOverride: blocker.path,
        ),
        throwsA(isA<TestFailure>()),
      );
    });

    testWidgets('writes non-empty PNG when output directory is writable', (
      tester,
    ) async {
      await tester.pumpWidget(const SizedBox(width: 40, height: 40));
      final outDir = Directory('${tmp.path}/shots');

      await captureSelfcheckShot(
        tester,
        prefix: 'TEST',
        androidDirName: 'shots',
        fileName: 'ok-shot',
        shotRootOverride: outDir.path,
      );

      final saved = File('${outDir.path}/ok-shot.png');
      expect(saved.existsSync(), isTrue);
      expect(saved.lengthSync(), greaterThan(0));
    });
  });

  group('removeSkinOrFail & cleanupSkinSelfcheck', () {
    test('removeSkinOrFail throws and keeps id on RemoveResult.failed even when row is already absent', () async {
      final fakeSkinOps = _FakeSkinOps((_) async => RemoveResult.failed);
      final container = ProviderContainer(
        overrides: [
          skinOpsProvider.overrideWithValue(fakeSkinOps),
          installedSkinRowsProvider.overrideWith(
            (_) => Stream.value(const <SkinRow>[]),
          ),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(installedSkinRowsProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(installedSkinRowsProvider.future);

      final installedByRun = {'skin-a'};
      await expectLater(
        removeSkinOrFail(
          container,
          'skin-a',
          installedByRun: installedByRun,
          pumpUntil: (cond, {required what}) async {
            if (!cond()) throw TestFailure('condition not met: $what');
          },
        ),
        throwsA(
          isA<TestFailure>().having(
            (f) => f.message,
            'message',
            contains('returned'),
          ),
        ),
      );
      expect(installedByRun, {'skin-a'});
    });

    test('removeSkinOrFail throws and keeps id when remove succeeds but row stays present', () async {
      final fakeSkinOps = _FakeSkinOps((_) async => RemoveResult.removed);
      final container = ProviderContainer(
        overrides: [
          skinOpsProvider.overrideWithValue(fakeSkinOps),
          installedSkinRowsProvider.overrideWith(
            (_) => Stream.value([_skinRow('skin-a')]),
          ),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(installedSkinRowsProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(installedSkinRowsProvider.future);

      final installedByRun = {'skin-a'};
      await expectLater(
        removeSkinOrFail(
          container,
          'skin-a',
          installedByRun: installedByRun,
          pumpUntil: (cond, {required what}) async {
            if (!cond()) throw TestFailure('timed out waiting for $what');
          },
        ),
        throwsA(
          isA<TestFailure>().having(
            (f) => f.message,
            'message',
            contains('disappeared'),
          ),
        ),
      );
      expect(installedByRun, {'skin-a'});
    });

    test('cleanupSkinSelfcheck fails and keeps skin id on RemoveResult.failed even when row is already absent', () async {
      final fakeSkinOps = _FakeSkinOps((_) async => RemoveResult.failed);
      final container = ProviderContainer(
        overrides: [
          skinOpsProvider.overrideWithValue(fakeSkinOps),
          installedSkinRowsProvider.overrideWith(
            (_) => Stream.value(const <SkinRow>[]),
          ),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(installedSkinRowsProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(installedSkinRowsProvider.future);

      final installedByRun = {'skin-a'};
      await expectLater(
        cleanupSkinSelfcheck(
          container: container,
          pumpUntil: (cond, {required what}) async {
            if (!cond()) throw TestFailure('timed out waiting for $what');
          },
          prefix: 'TEST',
          installedByRun: installedByRun,
        ),
        throwsA(
          isA<TestFailure>().having(
            (f) => f.message,
            'message',
            allOf(contains('skin-a'), contains('returned')),
          ),
        ),
      );
      expect(installedByRun, {'skin-a'});
    });

    test('cleanupSkinSelfcheck fails and keeps skin id when remove succeeds but row stays present', () async {
      final fakeSkinOps = _FakeSkinOps((_) async => RemoveResult.removed);
      final container = ProviderContainer(
        overrides: [
          skinOpsProvider.overrideWithValue(fakeSkinOps),
          installedSkinRowsProvider.overrideWith(
            (_) => Stream.value([_skinRow('skin-a')]),
          ),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(installedSkinRowsProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(installedSkinRowsProvider.future);

      final installedByRun = {'skin-a'};
      await expectLater(
        cleanupSkinSelfcheck(
          container: container,
          pumpUntil: (cond, {required what}) async {
            if (!cond()) throw TestFailure('timed out waiting for $what');
          },
          prefix: 'TEST',
          installedByRun: installedByRun,
        ),
        throwsA(
          isA<TestFailure>().having(
            (f) => f.message,
            'message',
            allOf(contains('skin-a'), contains('disappeared')),
          ),
        ),
      );
      expect(installedByRun, {'skin-a'});
    });

    test('cleanupSkinSelfcheck fails and keeps repo id on RepoRemoveResult.failed even when row is already absent', () async {
      final fakeStoreOps = _FakeStoreOps((_) async => RepoRemoveResult.failed);
      final container = ProviderContainer(
        overrides: [
          storeOpsProvider.overrideWithValue(fakeStoreOps),
          repoViewsProvider.overrideWith((_) => const AsyncData(<RepoView>[])),
        ],
      );
      addTearDown(container.dispose);

      final addedRepoIds = {10};
      await expectLater(
        cleanupSkinSelfcheck(
          container: container,
          pumpUntil: (cond, {required what}) async {
            if (!cond()) throw TestFailure('timed out waiting for $what');
          },
          prefix: 'TEST',
          installedByRun: <String>{},
          addedRepoIds: addedRepoIds,
        ),
        throwsA(
          isA<TestFailure>().having(
            (f) => f.message,
            'message',
            allOf(contains('repo 10'), contains('returned')),
          ),
        ),
      );
      expect(addedRepoIds, {10});
    });

    test('cleanupSkinSelfcheck fails and keeps repo id when remove succeeds but row stays present', () async {
      final fakeStoreOps = _FakeStoreOps((_) async => RepoRemoveResult.removed);
      final container = ProviderContainer(
        overrides: [
          storeOpsProvider.overrideWithValue(fakeStoreOps),
          repoViewsProvider.overrideWith((_) => AsyncData([_repoView(10)])),
        ],
      );
      addTearDown(container.dispose);

      final addedRepoIds = {10};
      await expectLater(
        cleanupSkinSelfcheck(
          container: container,
          pumpUntil: (cond, {required what}) async {
            if (!cond()) throw TestFailure('timed out waiting for $what');
          },
          prefix: 'TEST',
          installedByRun: <String>{},
          addedRepoIds: addedRepoIds,
        ),
        throwsA(
          isA<TestFailure>().having(
            (f) => f.message,
            'message',
            allOf(contains('repo 10'), contains('disappeared')),
          ),
        ),
      );
      expect(addedRepoIds, {10});
    });

    test('cleanupSkinSelfcheck attempts every item, retains failed ids, and fails at end', () async {
      final skins = [_skinRow('skin-fail'), _skinRow('skin-ok')];
      final repos = [_repoView(10), _repoView(20)];
      final skinCtrl = StreamController<List<SkinRow>>.broadcast();
      addTearDown(skinCtrl.close);
      var currentRepos = List<RepoView>.of(repos);

      final fakeSkinOps = _FakeSkinOps((id) async {
        if (id == 'skin-fail') return RemoveResult.failed;
        skins.removeWhere((r) => r.installId == id);
        skinCtrl.add(List.of(skins));
        return RemoveResult.removed;
      });
      final fakeStoreOps = _FakeStoreOps((id) async {
        if (id == 10) return RepoRemoveResult.failed;
        currentRepos = currentRepos.where((r) => r.id != id).toList();
        return RepoRemoveResult.removed;
      });

      final container = ProviderContainer(
        overrides: [
          skinOpsProvider.overrideWithValue(fakeSkinOps),
          storeOpsProvider.overrideWithValue(fakeStoreOps),
          installedSkinRowsProvider.overrideWith((_) async* {
            yield List.of(skins);
            yield* skinCtrl.stream;
          }),
          repoViewsProvider.overrideWith((ref) => AsyncData(currentRepos)),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(installedSkinRowsProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(installedSkinRowsProvider.future);
      final installedByRun = {'skin-fail', 'skin-ok'};
      final addedRepoIds = {10, 20};
      var restored = false;

      await expectLater(
        cleanupSkinSelfcheck(
          container: container,
          pumpUntil: (cond, {required what}) async {
            container.invalidate(repoViewsProvider);
            for (var i = 0; i < 5; i++) {
              await Future<void>.delayed(Duration.zero);
              if (cond()) return;
            }
            throw TestFailure('timed out waiting for $what');
          },
          prefix: 'TEST',
          installedByRun: installedByRun,
          addedRepoIds: addedRepoIds,
          restoreSteps: [() async => restored = true],
        ),
        throwsA(
          isA<TestFailure>().having(
            (f) => f.message,
            'message',
            allOf(contains('skin-fail'), contains('repo 10')),
          ),
        ),
      );

      expect(restored, isTrue);
      // Every item was attempted, not short-circuited on the first failure.
      expect(fakeSkinOps.removeCalls, ['skin-fail', 'skin-ok']);
      expect(fakeStoreOps.removeCalls, [10, 20]);
      // Successful items were dropped; failed items stay tracked.
      expect(installedByRun, {'skin-fail'});
      expect(addedRepoIds, {10});
    });
  });

  group('Riverpod 3 listener keep-alive (no external container.listen)', () {
    test('installSkinZipOrFail keeps installedSkinRowsProvider listened while awaiting .future and closes subscription after', () async {
      // Stream that only emits while actively listened (unpaused), matching
      // Riverpod 3 pausing providers with zero listeners.
      var active = 0;
      var paused = 0;
      late StreamController<List<SkinRow>> controller;
      controller = StreamController<List<SkinRow>>(
        onListen: () {
          active++;
          Future<void>.microtask(() {
            if (active > 0 && !controller.isClosed) {
              controller.add(const <SkinRow>[]);
            }
          });
        },
        onPause: () {
          active--;
          paused++;
        },
        onResume: () {
          active++;
          Future<void>.microtask(() {
            if (active > 0 && !controller.isClosed) {
              controller.add(const <SkinRow>[]);
            }
          });
        },
        onCancel: () {
          active--;
        },
      );
      addTearDown(controller.close);

      final fakeSkinOps = _FakeSkinOps(
        (_) async => RemoveResult.removed,
        onPrepareFile: (_) => SkinPrepareOperation(
          CancelToken(),
          const Stream.empty(),
          Future.value(Ok(_heldSkin('file:neon'))),
        ),
        onInstall: (_) async =>
            const SkinInstalled('file:neon', InstallOutcome.installed),
      );

      final container = ProviderContainer(
        overrides: [
          skinOpsProvider.overrideWithValue(fakeSkinOps),
          installedSkinRowsProvider.overrideWith((_) => controller.stream),
        ],
      );
      addTearDown(container.dispose);

      final installedByRun = <String>{};
      // No external container.listen: installSkinZipOrFail itself must keep
      // installedSkinRowsProvider alive so .future resolves instead of hanging.
      final id = await installSkinZipOrFail(
        container,
        '${tmp.path}/neon.zip',
        installedByRun: installedByRun,
      ).timeout(const Duration(seconds: 2));

      expect(id, 'file:neon');
      expect(installedByRun, {'file:neon'});
      // Subscription must be closed after installSkinZipOrFail returns.
      await Future<void>.delayed(Duration.zero);
      expect(active, 0);
      expect(paused, greaterThanOrEqualTo(1));
    });

    test('removeSkinOrFail and cleanupSkinSelfcheck keep stream-backed providers listened without external listeners', () async {
      final skins = <SkinRow>[_skinRow('skin-a'), _skinRow('skin-b')];
      final repos = <RepoView>[_repoView(7)];
      var skinActive = 0;
      var repoActive = 0;
      late StreamController<List<SkinRow>> skinCtrl;
      skinCtrl = StreamController<List<SkinRow>>(
        onListen: () {
          skinActive++;
          Future<void>.microtask(() {
            if (skinActive > 0 && !skinCtrl.isClosed) {
              skinCtrl.add(List.of(skins));
            }
          });
        },
        onPause: () => skinActive--,
        onResume: () {
          skinActive++;
          Future<void>.microtask(() {
            if (skinActive > 0 && !skinCtrl.isClosed) {
              skinCtrl.add(List.of(skins));
            }
          });
        },
        onCancel: () => skinActive--,
      );
      addTearDown(skinCtrl.close);

      late StreamController<List<RepoView>> repoCtrl;
      repoCtrl = StreamController<List<RepoView>>(
        onListen: () {
          repoActive++;
          Future<void>.microtask(() {
            if (repoActive > 0 && !repoCtrl.isClosed) {
              repoCtrl.add(List.of(repos));
            }
          });
        },
        onPause: () => repoActive--,
        onResume: () {
          repoActive++;
          Future<void>.microtask(() {
            if (repoActive > 0 && !repoCtrl.isClosed) {
              repoCtrl.add(List.of(repos));
            }
          });
        },
        onCancel: () => repoActive--,
      );
      addTearDown(repoCtrl.close);

      final fakeRepoStream = StreamProvider<List<RepoView>>(
        (_) => repoCtrl.stream,
      );
      final fakeSkinOps = _FakeSkinOps((id) async {
        skins.removeWhere((r) => r.installId == id);
        if (skinActive > 0 && !skinCtrl.isClosed) {
          skinCtrl.add(List.of(skins));
        }
        return RemoveResult.removed;
      });
      final fakeStoreOps = _FakeStoreOps((id) async {
        repos.removeWhere((r) => r.id == id);
        if (repoActive > 0 && !repoCtrl.isClosed) {
          repoCtrl.add(List.of(repos));
        }
        return RepoRemoveResult.removed;
      });

      final container = ProviderContainer(
        overrides: [
          skinOpsProvider.overrideWithValue(fakeSkinOps),
          storeOpsProvider.overrideWithValue(fakeStoreOps),
          installedSkinRowsProvider.overrideWith((_) => skinCtrl.stream),
          repoViewsProvider.overrideWith((ref) => ref.watch(fakeRepoStream)),
        ],
      );
      addTearDown(container.dispose);

      Future<void> poll(bool Function() cond, {required String what}) async {
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(Duration.zero);
          if (cond()) return;
        }
        throw TestFailure('timed out waiting for $what');
      }

      final installedByRun = {'skin-a', 'skin-b'};
      final addedRepoIds = {7};
      await removeSkinOrFail(
        container,
        'skin-a',
        installedByRun: installedByRun,
        pumpUntil: poll,
      );
      expect(installedByRun, {'skin-b'});

      await cleanupSkinSelfcheck(
        container: container,
        pumpUntil: poll,
        prefix: 'TEST',
        installedByRun: installedByRun,
        addedRepoIds: addedRepoIds,
      );
      expect(installedByRun, isEmpty);
      expect(addedRepoIds, isEmpty);

      // Subscriptions must be closed after helpers finish.
      await Future<void>.delayed(Duration.zero);
      expect(skinActive, 0);
      expect(repoActive, 0);
    });

    test(
      'withActiveProviders closes subscriptions when action throws',
      () async {
        var active = 0;
        final provider = StreamProvider<int>((ref) {
          final ctrl = StreamController<int>(
            onListen: () => active++,
            onPause: () => active--,
            onResume: () => active++,
            onCancel: () => active--,
          );
          ref.onDispose(ctrl.close);
          return ctrl.stream;
        });
        final container = ProviderContainer();
        addTearDown(container.dispose);

        await expectLater(
          withActiveProviders(container, [provider], () async {
            expect(active, 1);
            throw StateError('boom');
          }),
          throwsStateError,
        );
        await Future<void>.delayed(Duration.zero);
        expect(active, 0);
      },
    );
  });
}
