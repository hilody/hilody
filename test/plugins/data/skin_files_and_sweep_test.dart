import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/install/sweep_and_restore.dart';
import 'package:hilody/src/plugins/data/skins/skin_files.dart';
import 'package:hilody/src/plugins/data/skins/skin_rows.dart';
import 'package:hilody/src/plugins/data/skins/skin_sweeper.dart';
import 'package:hilody/src/plugins/data/skins/skin_writer.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/install_rules.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_id.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package_reader.dart';

import '../../database/support/test_db.dart';
import '../fixtures/image_bytes.dart';
import '../fixtures/zip_builders.dart';

SkinPackage _skinPkg({
  String id = 'neon',
  int version = 1,
  bool singlePreview = false,
}) {
  final preview = webpLossy(800, 320);
  final thumb = pngBytes(16, 16);
  final manifest = <String, Object?>{
    'schema': 1,
    'id': id,
    'version': version,
    'name': 'Skin $id',
    'author': 'hilody',
    'license': 'CC0-1.0',
    'description': 'Desc',
    'preview': {
      'seekbar': singlePreview
          ? 'preview/both.webp'
          : {
              'light': 'preview/seekbar-light.webp',
              'dark': 'preview/seekbar-dark.webp',
            },
    },
    'seekbar': {
      'track': {'kind': 'flat'},
      'thumb': {
        'image': 'assets/thumb.png',
        'size': [24, 24],
      },
    },
  };
  final zip = buildZip({
    'skin.json': utf8.encode(jsonEncode(manifest)),
    'assets/thumb.png': thumb,
    if (singlePreview)
      'preview/both.webp': preview
    else ...{
      'preview/seekbar-light.webp': preview,
      'preview/seekbar-dark.webp': preview,
    },
  });
  return switch (readSkinPackage(zip)) {
    Ok(:final value) => value,
    Err(:final error) => fail('bad fixture: $error'),
  };
}

class _FailingSkinRows extends SkinRows {
  _FailingSkinRows(super.db, {super.clock});

  bool failInstall = false;
  bool failSwitch = false;
  Completer<void>? liveFoldersGate;
  Completer<void>? liveFoldersEntered;

  @override
  Future<Set<String>> livePackageFolders() async {
    final keep = await super.livePackageFolders();
    if (liveFoldersEntered != null && !liveFoldersEntered!.isCompleted) {
      liveFoldersEntered!.complete();
    }
    if (liveFoldersGate != null) {
      await liveFoldersGate!.future;
    }
    return keep;
  }

  @override
  Future<(SkinInstallWrite, SkinRow)> installOrRevive(
    String installId,
    SkinDraft draft,
    SkinSource source,
  ) {
    if (failInstall) throw StateError('simulated install failure');
    return super.installOrRevive(installId, draft, source);
  }

  @override
  Future<({SkinRow old, SkinRow now})?> switchPackage(
    String installId,
    SkinDraft draft,
  ) {
    if (failSwitch) throw StateError('simulated switch failure');
    return super.switchPackage(installId, draft);
  }
}

void main() {
  late AppDatabase db;
  late Directory dir;
  late SkinRows rows;
  late SkinFiles files;
  var now = 1000;

  setUp(() {
    db = openTestDb();
    dir = Directory.systemTemp.createTempSync('hilody_skin_files_');
    now = 1000;
    rows = SkinRows(db, clock: () => ++now);
    files = SkinFiles(dir, clock: () => ++now);
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('writes skin.json, assets, and previews under <data>/skins/<id>/v<ver>-<ms>', () async {
    final installId = repoSkinInstallId(
      'https://r.example.com/skins.json',
      'neon',
    );
    expect(isSkinInstallIdShape(installId), isTrue);
    final pkg = _skinPkg();
    final folder = await files.write(installId, pkg);
    expect(folder, startsWith('v1-'));

    final base = Directory('${dir.path}/skins/$installId/$folder');
    expect(File('${base.path}/skin.json').existsSync(), isTrue);
    expect(File('${base.path}/assets/thumb.png').existsSync(), isTrue);
    expect(
      File('${base.path}/preview/seekbar-light.webp').existsSync(),
      isTrue,
    );
    expect(File('${base.path}/preview/seekbar-dark.webp').existsSync(), isTrue);

    final (_, row) = await rows.installOrRevive(
      installId,
      SkinDraft.fromPackage(pkg, packageDir: folder),
      const SkinSource.repo(repoUrl: 'https://r.example.com/skins.json'),
    );
    expect(await files.exists(row), isTrue);
    expect(await files.readAsset(row, 'thumb.png'), pkg.assets['thumb.png']);
    expect(
      await files.readSeekbarPreview(row, pkg.manifest, dark: false),
      pkg.seekbarPreview.light,
    );
    expect(
      await files.readSeekbarPreview(row, pkg.manifest, dark: true),
      pkg.seekbarPreview.dark,
    );
  });

  test(
    'single preview path writes once and serves both light and dark',
    () async {
      final installId = fileSkinInstallId('Skin mono', 'hilody');
      final pkg = _skinPkg(id: 'mono', singlePreview: true);
      final folder = await files.write(installId, pkg);
      final (_, row) = await rows.installOrRevive(
        installId,
        SkinDraft.fromPackage(pkg, packageDir: folder),
        const SkinSource.file(),
      );
      expect(
        await files.readSeekbarPreview(row, pkg.manifest, dark: false),
        isNotNull,
      );
      expect(
        await files.readSeekbarPreview(row, pkg.manifest, dark: true),
        isNotNull,
      );
    },
  );

  test('refuses non-skin install ids and cleans up half-written folder on write failure', () async {
    final pkg = _skinPkg();
    await expectLater(
      files.write('plugin-${'1' * 32}', pkg),
      throwsArgumentError,
    );

    var count = 0;
    final failing = SkinFiles(
      dir,
      clock: () => ++now,
      writeFile: (file, bytes) async {
        count++;
        if (count == 2) throw const FileSystemException('disk full');
        await file.writeAsBytes(bytes);
      },
    );
    final id = repoSkinInstallId('https://r.example.com/s.json', 'fail');
    await expectLater(
      failing.write(id, pkg),
      throwsA(isA<FileSystemException>()),
    );
    expect(Directory('${dir.path}/skins/$id').existsSync(), isFalse);
  });

  test(
    'writer updates by writing new folder, switching DB, then deleting old',
    () async {
      final writer = SkinWriter(rows: rows, files: files);
      final id = repoSkinInstallId('https://r.example.com/s.json', 'neon');
      const source = SkinSource.repo(repoUrl: 'https://r.example.com/s.json');

      final r1 = await writer.write(
        installId: id,
        package: _skinPkg(version: 1),
        source: source,
        mode: InstallMode.install,
      );
      expect(r1, isA<SkinInstalled>());
      final v1Dir = (await rows.liveById(id))!.packageDir!;

      final r2 = await writer.write(
        installId: id,
        package: _skinPkg(version: 2),
        source: source,
        mode: InstallMode.update,
      );
      expect(r2, isA<SkinInstalled>());
      final v2Dir = (await rows.liveById(id))!.packageDir!;
      expect(v2Dir, isNot(v1Dir));
      expect(Directory('${dir.path}/skins/$id/$v1Dir').existsSync(), isFalse);
      expect(Directory('${dir.path}/skins/$id/$v2Dir').existsSync(), isTrue);
    },
  );

  test('sweeper deletes orphan folders and findMissing reports repo vs file', () async {
    final sweeper = SkinSweeper(rows, files);
    final repoId = repoSkinInstallId('https://r.example.com/s.json', 'repo1');
    final fileId = fileSkinInstallId('Skin file1', 'hilody');
    final pkgRepo = _skinPkg(id: 'repo1');
    final pkgFile = _skinPkg(id: 'file1');

    final repoDir = await files.write(repoId, pkgRepo);
    final orphanDir = await files.write(repoId, pkgRepo);
    final fileDir = await files.write(fileId, pkgFile);

    await rows.installOrRevive(
      repoId,
      SkinDraft.fromPackage(pkgRepo, packageDir: repoDir),
      const SkinSource.repo(repoUrl: 'https://r.example.com/s.json'),
    );
    await rows.installOrRevive(
      fileId,
      SkinDraft.fromPackage(pkgFile, packageDir: fileDir),
      const SkinSource.file(),
    );

    expect(await sweeper.sweep(), 1);
    expect(
      Directory('${dir.path}/skins/$repoId/$orphanDir').existsSync(),
      isFalse,
    );
    expect(
      Directory('${dir.path}/skins/$repoId/$repoDir').existsSync(),
      isTrue,
    );
    expect(await sweeper.findMissing(), isEmpty);

    // Simulate cloud backup restore: folders gone on disk while DB rows remain.
    await files.deleteFolder(repoId, repoDir);
    await files.deleteFolder(fileId, fileDir);

    final missing = await sweeper.findMissing();
    expect(missing, isNotNull);
    expect(missing, hasLength(2));
    final byId = {for (final c in missing!) c.installId: c.action};
    expect(byId[repoId], RestoreAction.download);
    expect(byId[fileId], RestoreAction.pickFile);
  });

  test(
    'readAssetAt refuses symlinks at leaf and every directory ancestor',
    () async {
      final id = repoSkinInstallId('https://r.example.com/s.json', 'sym');
      final pkg = _skinPkg(id: 'sym');
      final folder = await files.write(id, pkg);
      final outside = File('${dir.path}/secret.png')
        ..writeAsBytesSync(Uint8List.fromList([1, 2, 3]));
      final link = Link('${dir.path}/skins/$id/$folder/assets/evil.png');
      link.createSync(outside.path);
      expect(await files.readAssetAt(id, folder, 'evil.png'), isNull);
    },
  );

  test(
    'readManifestAt returns skin.json as stored, never through a link',
    () async {
      final id = repoSkinInstallId('https://r.example.com/s.json', 'man');
      final pkg = _skinPkg(id: 'man');
      final folder = await files.write(id, pkg);
      expect(await files.readManifestAt(id, folder), pkg.manifestBytes);
      final manifest = '${dir.path}/skins/$id/$folder/skin.json';
      final outside = File('${dir.path}/outside.json')..writeAsStringSync('{}');
      File(manifest).deleteSync();
      Link(manifest).createSync(outside.path);
      expect(await files.readManifestAt(id, folder), isNull);
    },
  );

  group('symlink boundary at every directory level', () {
    test(
      'refuses a linked skins root and preserves outside sentinel',
      () async {
        final outside = Directory('${dir.path}/outside_root')..createSync();
        final id = repoSkinInstallId(
          'https://r.example.com/s.json',
          'rootlink',
        );
        final fakeVer = Directory('${outside.path}/$id/v1-100')
          ..createSync(recursive: true);
        final sentinel = File('${fakeVer.path}/sentinel.txt')
          ..writeAsStringSync('keep');
        File('${fakeVer.path}/skin.json').writeAsStringSync('{}');
        Directory('${fakeVer.path}/assets').createSync();
        File('${fakeVer.path}/assets/thumb.png')
            .writeAsBytesSync(pngBytes(8, 8));
        Link('${dir.path}/skins').createSync(outside.path);

        final pkg = _skinPkg(id: 'rootlink');
        await expectLater(
          files.write(id, pkg),
          throwsA(isA<FileSystemException>()),
        );
        expect(await files.listFolders(), isEmpty);
        expect(await files.readAssetAt(id, 'v1-100', 'thumb.png'), isNull);
        expect(await files.deleteFolder(id, 'v1-100'), isFalse);

        final (_, row) = await rows.installOrRevive(
          id,
          SkinDraft.fromPackage(pkg, packageDir: 'v1-100'),
          const SkinSource.repo(repoUrl: 'https://r.example.com/s.json'),
        );
        expect(await files.exists(row), isFalse);
        expect(
          await files.readSeekbarPreview(row, pkg.manifest, dark: false),
          isNull,
        );

        final sweeper = SkinSweeper(rows, files);
        expect(await sweeper.sweep(), 0);
        expect(sentinel.existsSync(), isTrue);
      },
    );

    test(
      'refuses a linked install-id directory and preserves outside sentinel',
      () async {
        final outside = Directory('${dir.path}/outside_install')..createSync();
        final fakeVer = Directory('${outside.path}/v1-200')..createSync();
        final sentinel = File('${fakeVer.path}/sentinel.txt')
          ..writeAsStringSync('keep');
        File('${fakeVer.path}/skin.json').writeAsStringSync('{}');
        Directory('${fakeVer.path}/assets').createSync();
        File('${fakeVer.path}/assets/thumb.png')
            .writeAsBytesSync(pngBytes(8, 8));

        final id = repoSkinInstallId('https://r.example.com/s.json', 'idlink');
        Directory('${dir.path}/skins').createSync(recursive: true);
        Link('${dir.path}/skins/$id').createSync(outside.path);

        final pkg = _skinPkg(id: 'idlink');
        await expectLater(
          files.write(id, pkg),
          throwsA(isA<FileSystemException>()),
        );
        expect(await files.listFolders(), isEmpty);
        expect(await files.readAssetAt(id, 'v1-200', 'thumb.png'), isNull);
        expect(await files.deleteFolder(id, 'v1-200'), isFalse);

        final (_, row) = await rows.installOrRevive(
          id,
          SkinDraft.fromPackage(pkg, packageDir: 'v1-200'),
          const SkinSource.repo(repoUrl: 'https://r.example.com/s.json'),
        );
        expect(await files.exists(row), isFalse);
        expect(
          await files.readSeekbarPreview(row, pkg.manifest, dark: false),
          isNull,
        );

        final sweeper = SkinSweeper(rows, files);
        expect(await sweeper.sweep(), 0);
        expect(sentinel.existsSync(), isTrue);
      },
    );

    test(
      'refuses a linked version directory and preserves outside sentinel',
      () async {
        final outside = Directory('${dir.path}/outside_ver')..createSync();
        final sentinel = File('${outside.path}/sentinel.txt')
          ..writeAsStringSync('keep');
        File('${outside.path}/skin.json').writeAsStringSync('{}');
        Directory('${outside.path}/assets').createSync();
        File('${outside.path}/assets/thumb.png')
            .writeAsBytesSync(pngBytes(8, 8));
        Directory('${outside.path}/preview').createSync();
        File('${outside.path}/preview/seekbar-light.webp')
            .writeAsBytesSync(webpLossy(800, 320));

        final id = repoSkinInstallId('https://r.example.com/s.json', 'verlink');
        Directory('${dir.path}/skins/$id').createSync(recursive: true);
        Link('${dir.path}/skins/$id/v1-300').createSync(outside.path);

        final pkg = _skinPkg(id: 'verlink');
        expect(await files.listFolders(), isEmpty);
        expect(await files.readAssetAt(id, 'v1-300', 'thumb.png'), isNull);
        expect(await files.deleteFolder(id, 'v1-300'), isFalse);

        final (_, row) = await rows.installOrRevive(
          id,
          SkinDraft.fromPackage(pkg, packageDir: 'v1-300'),
          const SkinSource.repo(repoUrl: 'https://r.example.com/s.json'),
        );
        expect(await files.exists(row), isFalse);
        expect(
          await files.readSeekbarPreview(row, pkg.manifest, dark: false),
          isNull,
        );

        final sweeper = SkinSweeper(rows, files);
        expect(await sweeper.sweep(), 0);
        expect(sentinel.existsSync(), isTrue);
      },
    );
  });

  test('sweep prunes verified-empty install parents without touching non-skin or linked dirs', () async {
    final emptyId = repoSkinInstallId('https://r.example.com/s.json', 'empty');
    final emptyParent = Directory('${dir.path}/skins/$emptyId')
      ..createSync(recursive: true);
    final unrelated = Directory('${dir.path}/skins/keep-me')..createSync();

    final outsideEmpty = Directory('${dir.path}/outside_empty')..createSync();
    final linkedId = repoSkinInstallId('https://r.example.com/s.json', 'lnke');
    Link('${dir.path}/skins/$linkedId').createSync(outsideEmpty.path);

    final sweeper = SkinSweeper(rows, files);
    await sweeper.sweep();

    expect(emptyParent.existsSync(), isFalse);
    expect(unrelated.existsSync(), isTrue);
    expect(outsideEmpty.existsSync(), isTrue);
  });

  group('SkinWriter failure paths clean up newly written folders', () {
    test(
      'alreadyLive deletes the newly written folder and returns reviewStale',
      () async {
        final writer = SkinWriter(rows: rows, files: files);
        final id = repoSkinInstallId('https://r.example.com/s.json', 'live');
        const source = SkinSource.repo(repoUrl: 'https://r.example.com/s.json');

        expect(
          await writer.write(
            installId: id,
            package: _skinPkg(id: 'live', version: 1),
            source: source,
            mode: InstallMode.install,
          ),
          isA<SkinInstalled>(),
        );
        final liveDir = (await rows.liveById(id))!.packageDir!;

        final second = await writer.write(
          installId: id,
          package: _skinPkg(id: 'live', version: 2),
          source: source,
          mode: InstallMode.install,
        );
        expect(
          second,
          isA<SkinInstallRefused>().having(
            (r) => r.failure,
            'failure',
            InstallFailure.reviewStale,
          ),
        );
        final remaining = await files.listFolders();
        expect(remaining.map((f) => f.key), ['$id/$liveDir']);
      },
    );

    test('switchPackage returning null deletes the new folder and returns pluginGone', () async {
      final writer = SkinWriter(rows: rows, files: files);
      final id = repoSkinInstallId('https://r.example.com/s.json', 'gone');
      const source = SkinSource.repo(repoUrl: 'https://r.example.com/s.json');

      await writer.write(
        installId: id,
        package: _skinPkg(id: 'gone', version: 1),
        source: source,
        mode: InstallMode.install,
      );
      final (_, oldDir) = await rows.remove(id);
      if (oldDir != null) await files.deleteFolder(id, oldDir);

      final result = await writer.write(
        installId: id,
        package: _skinPkg(id: 'gone', version: 2),
        source: source,
        mode: InstallMode.update,
      );
      expect(
        result,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.pluginGone,
        ),
      );
      expect(Directory('${dir.path}/skins/$id').existsSync(), isFalse);
      expect(await files.listFolders(), isEmpty);
    });

    test('database exception on install deletes the new folder and returns databaseFailed', () async {
      final failingRows = _FailingSkinRows(db, clock: () => ++now)
        ..failInstall = true;
      final writer = SkinWriter(rows: failingRows, files: files);
      final id = repoSkinInstallId('https://r.example.com/s.json', 'dbfail');

      final result = await writer.write(
        installId: id,
        package: _skinPkg(id: 'dbfail', version: 1),
        source: const SkinSource.repo(repoUrl: 'https://r.example.com/s.json'),
        mode: InstallMode.install,
      );
      expect(
        result,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.databaseFailed,
        ),
      );
      expect(Directory('${dir.path}/skins/$id').existsSync(), isFalse);
      expect(await files.listFolders(), isEmpty);
    });

    test('database exception on update deletes the new folder while preserving the old folder', () async {
      final failingRows = _FailingSkinRows(db, clock: () => ++now);
      final writer = SkinWriter(rows: failingRows, files: files);
      final id = repoSkinInstallId('https://r.example.com/s.json', 'swfail');
      const source = SkinSource.repo(repoUrl: 'https://r.example.com/s.json');

      expect(
        await writer.write(
          installId: id,
          package: _skinPkg(id: 'swfail', version: 1),
          source: source,
          mode: InstallMode.install,
        ),
        isA<SkinInstalled>(),
      );
      final oldDir = (await failingRows.liveById(id))!.packageDir!;

      failingRows.failSwitch = true;
      final result = await writer.write(
        installId: id,
        package: _skinPkg(id: 'swfail', version: 2),
        source: source,
        mode: InstallMode.update,
      );
      expect(
        result,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.databaseFailed,
        ),
      );
      final remaining = await files.listFolders();
      expect(remaining.map((f) => f.key), ['$id/$oldDir']);
      expect(Directory('${dir.path}/skins/$id/$oldDir').existsSync(), isTrue);
      expect((await failingRows.liveById(id))!.version, 1);
    });
  });

  group('cross-process storage lock', () {
    test('serializes an independent sweeper and writer sharing the same skins root', () async {
      final sweeperRows = _FailingSkinRows(db, clock: () => ++now)
        ..liveFoldersEntered = Completer<void>()
        ..liveFoldersGate = Completer<void>();
      final sweeper = SkinSweeper(
        sweeperRows,
        SkinFiles(dir, clock: () => ++now),
      );

      final writerFiles = SkinFiles(dir, clock: () => ++now);
      final writer = SkinWriter(rows: rows, files: writerFiles);
      final id = repoSkinInstallId('https://r.example.com/s.json', 'race');

      // Sweeper snapshots empty live set and pauses while still holding lock.
      final sweepFuture = sweeper.sweep();
      await sweeperRows.liveFoldersEntered!.future;

      // Independent writer tries to install; must wait for the sweep to finish
      // instead of creating a folder while sweep holds a stale snapshot.
      var writeDone = false;
      final writeFuture = writer
          .write(
            installId: id,
            package: _skinPkg(id: 'race', version: 1),
            source: const SkinSource.repo(
              repoUrl: 'https://r.example.com/s.json',
            ),
            mode: InstallMode.install,
          )
          .then((r) {
            writeDone = true;
            return r;
          });

      await pumpEventQueue();
      expect(writeDone, isFalse);

      sweeperRows.liveFoldersGate!.complete();
      expect(await sweepFuture, 0);
      expect(await writeFuture, isA<SkinInstalled>());

      final liveDir = (await rows.liveById(id))!.packageDir!;
      expect(Directory('${dir.path}/skins/$id/$liveDir').existsSync(), isTrue);
    });

    test('blocks until another OS process releases the file lock', () async {
      final holderScript = File('${dir.path}/hold_lock.dart')
        ..writeAsStringSync('''
import 'dart:io';

Future<void> main(List<String> args) async {
  final file = File(args.first);
  file.parent.createSync(recursive: true);
  final raf = file.openSync(mode: FileMode.append);
  raf.lockSync(FileLock.blockingExclusive);
  stdout.writeln('LOCKED');
  await stdout.flush();
  await stdin.drain<void>();
  raf.unlockSync();
  raf.closeSync();
}
''');
      final child = await Process.start('dart', [
        holderScript.path,
        files.lockFile.path,
      ]);
      addTearDown(() => child.kill());

      final locked = Completer<void>();
      child.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            if (line.trim() == 'LOCKED' && !locked.isCompleted) {
              locked.complete();
            }
          });
      await locked.future.timeout(const Duration(seconds: 15));

      final sweeper = SkinSweeper(rows, files);
      var sweepDone = false;
      final sweepFuture = sweeper.sweep().then((n) {
        sweepDone = true;
        return n;
      });

      // reuse-ok: test-real-sleep: negative-wait: OS lock held by child process
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(sweepDone, isFalse);

      await child.stdin.close();
      expect(await child.exitCode, 0);
      expect(await sweepFuture, 0);
      expect(sweepDone, isTrue);
    });
  });

  group('bounded read timeout and handle cleanup', () {
    test('delayed open completing after timeout closes late handle once with no unhandled error', () async {
      final id = repoSkinInstallId('https://r.example.com/s.json', 'lateop');
      final pkg = _skinPkg(id: 'lateop');
      final folder = await files.write(id, pkg);

      final openGate = Completer<SkinReadHandle>();
      final handle = _ControlledHandle();
      final reader = _ControlledFileReader(
        onLength: (_) async => 8,
        onOpen: (_) => openGate.future,
      );
      final bounded = SkinFiles(dir, clock: () => now, fileReader: reader);

      await expectLater(
        bounded.readAssetAt(
          id,
          folder,
          'thumb.png',
          timeout: const Duration(milliseconds: 10),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(handle.closeCount, 0);

      openGate.complete(handle);
      await pumpEventQueue();
      expect(handle.closeCount, 1);
    });

    test('delayed read completing after timeout waits to close until read settles and closes once', () async {
      final id = repoSkinInstallId('https://r.example.com/s.json', 'laterd');
      final pkg = _skinPkg(id: 'laterd');
      final folder = await files.write(id, pkg);

      final readGate = Completer<Uint8List>();
      final handle = _ControlledHandle(onRead: (_) => readGate.future);
      final reader = _ControlledFileReader(
        onLength: (_) async => 8,
        onOpen: (_) async => handle,
      );
      final bounded = SkinFiles(dir, clock: () => now, fileReader: reader);

      await expectLater(
        bounded.readAssetAt(
          id,
          folder,
          'thumb.png',
          timeout: const Duration(milliseconds: 10),
        ),
        throwsA(isA<TimeoutException>()),
      );
      // Must NOT call close while read is still pending.
      expect(handle.closeWhilePending, isFalse);
      expect(handle.closeCount, 0);

      readGate.complete(Uint8List.fromList([1, 2, 3]));
      await pumpEventQueue();
      expect(handle.closeWhilePending, isFalse);
      expect(handle.closeCount, 1);
    });

    test('delayed read failing after timeout still closes handle once and logs error', () async {
      final id = repoSkinInstallId('https://r.example.com/s.json', 'lateer');
      final pkg = _skinPkg(id: 'lateer');
      final folder = await files.write(id, pkg);

      final logs = <LogRecord>[];
      final logSub = Logger('skin_files').onRecord.listen(logs.add);
      addTearDown(logSub.cancel);

      final readGate = Completer<Uint8List>();
      final handle = _ControlledHandle(
        onRead: (_) => readGate.future,
        closeError: const FileSystemException('close failed'),
      );
      final reader = _ControlledFileReader(
        onLength: (_) async => 8,
        onOpen: (_) async => handle,
      );
      final bounded = SkinFiles(dir, clock: () => now, fileReader: reader);

      await expectLater(
        bounded.readAssetAt(
          id,
          folder,
          'thumb.png',
          timeout: const Duration(milliseconds: 10),
        ),
        throwsA(isA<TimeoutException>()),
      );

      readGate.completeError(const FileSystemException('late read failure'));
      await pumpEventQueue();
      expect(handle.closeWhilePending, isFalse);
      expect(handle.closeCount, 1);
      expect(
        logs.any((r) => r.message.contains('Late skin file read failed')),
        isTrue,
      );
      expect(
        logs.any((r) => r.message.contains('Closing skin file handle failed')),
        isTrue,
      );
    });

    test('one shared deadline covers length + open + read and closes handle when budget expires before read', () async {
      final id = repoSkinInstallId('https://r.example.com/s.json', 'budget');
      final pkg = _skinPkg(id: 'budget');
      final folder = await files.write(id, pkg);

      var fakeNow = 1000;
      var readCalled = false;
      final handle = _ControlledHandle(
        onRead: (_) async {
          readCalled = true;
          return Uint8List.fromList([1]);
        },
      );
      final reader = _ControlledFileReader(
        onLength: (_) async {
          fakeNow += 1200;
          return 8;
        },
        onOpen: (_) async {
          fakeNow += 900;
          return handle;
        },
      );
      final bounded = SkinFiles(dir, clock: () => fakeNow, fileReader: reader);

      await expectLater(
        bounded.readAssetAt(
          id,
          folder,
          'thumb.png',
          timeout: const Duration(seconds: 2),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(readCalled, isFalse);
      expect(handle.closeCount, 1);
    });

    test('readSeekbarPreview logs timeout and returns null', () async {
      final id = repoSkinInstallId('https://r.example.com/s.json', 'prevto');
      final pkg = _skinPkg(id: 'prevto');
      final folder = await files.write(id, pkg);
      final (_, row) = await rows.installOrRevive(
        id,
        SkinDraft.fromPackage(pkg, packageDir: folder),
        const SkinSource.repo(repoUrl: 'https://r.example.com/s.json'),
      );

      final logs = <LogRecord>[];
      final logSub = Logger('skin_files').onRecord.listen(logs.add);
      addTearDown(logSub.cancel);

      final openGate = Completer<SkinReadHandle>();
      final lateHandle = _ControlledHandle();
      final reader = _ControlledFileReader(
        onLength: (_) async => 8,
        onOpen: (_) => openGate.future,
      );
      final bounded = SkinFiles(dir, clock: () => now, fileReader: reader);

      final bytes = await bounded.readSeekbarPreview(
        row,
        pkg.manifest,
        dark: false,
        timeout: const Duration(milliseconds: 10),
      );
      expect(bytes, isNull);
      expect(
        logs.any((r) => r.message.contains('Skin preview read timed out')),
        isTrue,
      );

      openGate.complete(lateHandle);
      await pumpEventQueue();
      expect(lateHandle.closeCount, 1);
    });
  });
}

class _ControlledHandle implements SkinReadHandle {
  _ControlledHandle({this.onRead, this.closeError});

  final Future<Uint8List> Function(int count)? onRead;
  final Object? closeError;

  bool _pendingRead = false;
  bool closeWhilePending = false;
  int closeCount = 0;

  @override
  Future<Uint8List> read(int count) async {
    _pendingRead = true;
    try {
      if (onRead != null) return await onRead!(count);
      return Uint8List(0);
    } finally {
      _pendingRead = false;
    }
  }

  @override
  Future<void> close() async {
    closeCount++;
    if (_pendingRead) {
      closeWhilePending = true;
      throw const FileSystemException(
        'An async operation is currently pending',
      );
    }
    if (closeError != null) throw closeError!;
  }
}

class _ControlledFileReader implements SkinFileReader {
  _ControlledFileReader({required this.onLength, required this.onOpen});

  final Future<int> Function(File file) onLength;
  final Future<SkinReadHandle> Function(File file) onOpen;

  @override
  Future<int> length(File file) => onLength(file);

  @override
  Future<SkinReadHandle> open(File file) => onOpen(file);
}
