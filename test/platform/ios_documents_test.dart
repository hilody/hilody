import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/ios_app_paths.dart';
import 'package:hilody/src/platform/data/ios_documents.dart';
import 'package:hilody/src/platform/data/ios_storage_volumes.dart';
import 'package:hilody/src/platform/data/local_files/documents_audio_catalog.dart';
import 'package:hilody/src/platform/domain/local_audio_catalog.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';

const _container =
    '/var/mobile/Containers/Data/Application/'
    '12345678-ABCD-4ABC-8ABC-1234567890AB';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Files retains only the music choice, keyed by the exact picker path',
    () async {
      const channel = MethodChannel('hilody/documents');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'openAccess') {
          return [
            {
              'id': 7,
              'ok': true,
              'path': '/new',
              'bookmark': Uint8List.fromList([2]),
            },
          ];
        }
        if (call.method == 'pickFolder') {
          return {
            'path': '/music',
            'bookmark': Uint8List.fromList([1]),
          };
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final catalog = DocumentsAudioCatalog();
      expect(await catalog.pickFolder(), '/music');
      expect(calls.last.arguments, containsPair('persist', false));
      expect(catalog.takeBookmark('/music'), isNull);
      expect(
        await catalog.pickMusicFolder(initialDirectory: '/start'),
        '/music',
      );
      expect(calls.last.arguments, {
        'initialDirectory': '/start',
        'persist': true,
      });
      expect(catalog.takeBookmark('/other'), isNull);
      final bytes = catalog.takeBookmark('/music')!;
      expect(bytes, [1]);
      expect(catalog.takeBookmark('/music'), isNull);
      final access = (await catalog.openAccess([
        (id: 7, bookmark: bytes, root: '/music'),
        (id: 8, bookmark: bytes, root: '/other'),
      ])).single;
      expect(calls.last.arguments, [
        {'id': 7, 'bookmark': bytes, 'root': '/music'},
        {'id': 8, 'bookmark': bytes, 'root': '/other'},
      ]);
      expect(access.bookmark, [2]);
      expect(access.path, '/new');
      await catalog.adoptAccess(7, '/music');
      expect(calls.last.arguments, {'id': 7, 'path': '/music'});
      await catalog.closeAccess(7);
      expect(calls.last.arguments, {'id': 7});
      await catalog.pickMusicFolder();
      await catalog.discardAccess('/music');
      expect(calls.last.method, 'discardAccess');
      expect(calls.last.arguments, {'path': '/music'});
      expect(catalog.takeBookmark('/music'), isNull);
    },
  );
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('hilody_ios_docs'));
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
    expect(catalog.folderChoice, FolderChoice.filesDialog);
    expect(await catalog.suggestedMusicFolder(), tmp.path);
    final listing = await catalog.listAudio(
      root: tmp.path,
      excludedKeys: const {},
    );
    expect(listing.reachable, isTrue);
    expect(listing.audio, hasLength(1));
  });

  test('Documents is the internal storage', () async {
    const documents = '/private$_container/Documents';
    const volumes = IosStorageVolumes(documents);
    const volume = StorageVolume(
      root: documents,
      kind: StorageVolumeKind.internal,
    );
    expect(await volumes.list(), [volume]);
    expect(volumes.volumeOf('$documents/Rock'), volume);
    expect(
      volumes.volumeOf(documents.replaceFirst('12345678', '87654321')),
      otherVolume,
    );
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
