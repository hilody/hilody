import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/data/ios_app_paths.dart';
import 'package:kanaru/src/platform/data/ios_documents.dart';
import 'package:kanaru/src/platform/data/ios_storage_volumes.dart';
import 'package:kanaru/src/platform/data/local_files/documents_audio_catalog.dart';
import 'package:kanaru/src/platform/domain/local_audio_catalog.dart';
import 'package:kanaru/src/platform/domain/storage_volumes.dart';

const _container =
    '/var/mobile/Containers/Data/Application/'
    '12345678-ABCD-4ABC-8ABC-1234567890AB';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('kanaru_ios_docs'));
  tearDown(() => tmp.deleteSync(recursive: true));

  List<String> names() =>
      [for (final e in tmp.listSync()) e.path.split('/').last]..sort();

  test('iosDocumentsOf finds Documents in every path form', () {
    const documents = '$_container/Documents';
    expect(iosDocumentsOf(documents), documents);
    expect(iosDocumentsOf('$documents/Rock/a.flac'), documents);
    expect(iosDocumentsOf('/private$documents/Rock'), '/private$documents');
    const hosted =
        '$documents/Data/Application/'
        '87654321-DCBA-4CBA-8CBA-BA0987654321/Documents';
    expect(iosDocumentsOf('$hosted/Rock/a.flac'), hosted);
    expect(iosDocumentsOf('$_container/Documents2/a'), isNull);
    expect(iosDocumentsOf('$_container/Library'), isNull);
    expect(iosDocumentsOf('/home/me/Documents'), isNull);
  });

  test('an empty folder gets a note, once', () async {
    await ensureDocumentsVisible(() async => tmp.path);
    expect(names(), [documentsNoteName]);
    await ensureDocumentsVisible(() async => tmp.path);
    expect(names(), [documentsNoteName]);
  });

  test('hidden files do not count as content', () async {
    File('${tmp.path}/.DS_Store').createSync();
    await ensureDocumentsVisible(() async => tmp.path);
    expect(names(), ['.DS_Store', documentsNoteName]);
  });

  test('a folder with music gets no note', () async {
    Directory('${tmp.path}/Album').createSync();
    await ensureDocumentsVisible(() async => tmp.path);
    expect(names(), ['Album']);
  });

  test('a folder that cannot be read is not an error', () async {
    await ensureDocumentsVisible(() async => '${tmp.path}/none');
    await ensureDocumentsVisible(() async => throw StateError('no path'));
    expect(names(), isEmpty);
  });

  test('the catalog lists Documents and skips the note', () async {
    File('${tmp.path}/a.mp3').writeAsStringSync('x');
    File('${tmp.path}/$documentsNoteName').writeAsStringSync('x');
    final catalog = DocumentsAudioCatalog(documentsPath: () async => tmp.path);
    expect(catalog.folderChoice, FolderChoice.fixedFolder);
    expect(await catalog.suggestedMusicFolder(), tmp.path);
    final listing = await catalog.listAudio(
      root: tmp.path,
      excludedKeys: const {},
    );
    expect(listing.reachable, isTrue);
    expect(listing.audio, hasLength(1));
    expect(catalog.pickFolder, throwsUnsupportedError);
  });

  test('Documents is the internal storage', () async {
    const documents = '/private$_container/Documents';
    final volumes = IosStorageVolumes(documentsPath: () async => documents);
    const volume = StorageVolume(
      root: documents,
      kind: StorageVolumeKind.internal,
    );
    expect(await volumes.list(), [volume]);
    expect(volumes.volumeOf('$documents/Rock'), volume);
    expect(volumes.volumeOf('/elsewhere'), otherVolume);
  });

  test('app data stays out of Documents', () {
    final paths = IosAppPaths(
      support: Directory('$_container/Library/Application Support'),
      cacheDir: Directory('$_container/Library/Caches'),
    );
    for (final dir in [paths.dataDir, paths.configDir, paths.cacheDir]) {
      expect(dir.path, startsWith('$_container/Library/'));
    }
    expect(paths.dataDir.path, isNot(paths.configDir.path));
  });
}
