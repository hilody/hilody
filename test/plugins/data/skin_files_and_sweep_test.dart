import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/install/sweep_and_restore.dart';
import 'package:hilody/src/plugins/data/skins/skin_files.dart';
import 'package:hilody/src/plugins/data/skins/skin_rows.dart';
import 'package:hilody/src/plugins/data/skins/skin_sweeper.dart';
import 'package:hilody/src/plugins/data/skins/skin_writer.dart';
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

  test('readAssetAt refuses symlinks', () async {
    final id = repoSkinInstallId('https://r.example.com/s.json', 'sym');
    final pkg = _skinPkg(id: 'sym');
    final folder = await files.write(id, pkg);
    final outside = File('${dir.path}/secret.png')
      ..writeAsBytesSync(Uint8List.fromList([1, 2, 3]));
    final link = Link('${dir.path}/skins/$id/$folder/assets/evil.png');
    link.createSync(outside.path);
    expect(await files.readAssetAt(id, folder, 'evil.png'), isNull);
  });
}
