import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/platform/domain/local_audio_catalog.dart';
import 'package:hilody/src/storage/data/root_presence.dart';

class _Catalog with NoFolderAccess implements LocalAudioCatalog {
  _Catalog({this.android = false, this.documents, this.reachable = true});

  final bool android;
  final String? documents;
  final bool reachable;

  @override
  Future<AudioListing> listAudio({
    required String root,
    required Set<String> excludedKeys,
    int skipShorterThanMs = 0,
    bool respectNomedia = false,
  }) async =>
      reachable ? const AudioListing() : const AudioListing.unreachable();

  @override
  Future<AudioFoldersResult> audioFolders({int minDurationMs = 30000}) async =>
      const AudioFoldersListed([]);

  @override
  Future<MediaIndexRefresh> refreshMediaIndex({
    required List<String> volumeRoots,
    required List<String> folders,
  }) async => MediaIndexRefresh.done;
  @override
  Future<String?> suggestedMusicFolder() async => documents;
  @override
  Future<String> canonicalize(String path) async => path;
  @override
  FolderChoice get folderChoice => documents != null
      ? FolderChoice.filesDialog
      : android
      ? FolderChoice.mediaStoreSheet
      : FolderChoice.systemDialog;
  @override
  Future<String?> pickFolder({String? initialDirectory}) async => null;
}

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('hilody_presence_test');
    root = '${tmp.path}/usb';
    Directory(root).createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void addFile() => File('$root/a.mp3').writeAsStringSync('x');

  test('another app Documents must have an entry', () async {
    final other =
        '${tmp.path}/Data/Application/11111111-AAAA-4AAA-8AAA-111111111111/Documents';
    Directory(other).createSync(recursive: true);
    final check = rootPresenceCheck(
      catalog: _Catalog(documents: root),
      root: other,
    );
    expect((await check()).present, isFalse);
    File('$other/a').createSync();
    expect((await check()).present, isTrue);
  });

  test(
    'our Documents folder on iOS needs no mounts and may be empty',
    () async {
      final warnings = <String>[];
      final check = rootPresenceCheck(
        catalog: _Catalog(documents: root),
        root: root,
        readMounts: () => const {},
        warn: warnings.add,
      );
      final empty = await check();
      expect(empty.present, isTrue);
      expect(empty.mountsUnreadable, isFalse);
      expect(warnings, isEmpty);
      Directory(root).deleteSync();
      expect((await check()).present, isFalse);
    },
  );

  test('a folder with content and unchanged mounts is present', () async {
    addFile();
    final check = rootPresenceCheck(
      catalog: _Catalog(),
      root: root,
      readMounts: () => {root, '/'},
    );
    final p = await check();
    expect(p.present, isTrue);
    expect(p.lostPrefixes, isEmpty);
  });

  test(
    'an empty folder left by an unmounted mount point is not present',
    () async {
      addFile();
      var mounted = true;
      final check = rootPresenceCheck(
        catalog: _Catalog(),
        root: root,
        readMounts: () => mounted ? {root} : {'/'},
      );
      // The drive is unplugged: the mount point stays as an empty folder.
      File('$root/a.mp3').deleteSync();
      mounted = false;
      expect((await check()).present, isFalse);
    },
  );

  test('an existing empty folder is not present even without mounts', () async {
    final check = rootPresenceCheck(
      catalog: _Catalog(),
      root: root,
      readMounts: () => {'/'},
    );
    expect((await check()).present, isFalse);
  });

  test('content with the mount gone is not present', () async {
    addFile();
    var mounted = true;
    final check = rootPresenceCheck(
      catalog: _Catalog(),
      root: root,
      readMounts: () => mounted ? {tmp.path} : {'/'},
    );
    mounted = false;
    expect((await check()).present, isFalse);
  });

  test('a missing folder is not present', () async {
    final check = rootPresenceCheck(
      catalog: _Catalog(),
      root: '${tmp.path}/nope',
      readMounts: () => {'/'},
    );
    expect((await check()).present, isFalse);
  });

  test('an unreadable mounts file changes nothing', () async {
    addFile();
    var calls = 0;
    final check = rootPresenceCheck(
      catalog: _Catalog(),
      root: root,
      readMounts: () => calls++ == 0 ? {root} : <String>{},
    );
    final p = await check();
    expect(p.present, isTrue);
    expect(p.mountsUnreadable, isTrue);
  });

  test(
    'a mounts file unreadable from the start warns and is flagged',
    () async {
      addFile();
      final warnings = <LogRecord>[];
      final sub = Logger.root.onRecord
          .where((r) => r.level >= Level.WARNING)
          .listen(warnings.add);
      addTearDown(sub.cancel);
      final check = rootPresenceCheck(
        catalog: _Catalog(),
        root: root,
        readMounts: () => <String>{},
      );
      final p = await check();
      await Future<void>.delayed(Duration.zero);
      expect(p.present, isTrue);
      expect(p.mountsUnreadable, isTrue);
      expect(
        warnings.where((r) => r.message.contains('unreadable')),
        isNotEmpty,
      );
    },
  );

  test('a readable mounts file is not flagged', () async {
    addFile();
    final check = rootPresenceCheck(
      catalog: _Catalog(),
      root: root,
      readMounts: () => {'/'},
    );
    expect((await check()).mountsUnreadable, isFalse);
  });

  test('a nested mount that vanished is reported by prefix', () async {
    addFile();
    Directory('$root/nas').createSync();
    var mounted = true;
    final check = rootPresenceCheck(
      catalog: _Catalog(),
      root: '$root/',
      readMounts: () => mounted ? {'/', '$root/nas'} : {'/'},
    );
    mounted = false;
    final p = await check();
    expect(p.present, isTrue);
    expect(p.lostPrefixes, ['nas/']);
    expect(p.isLost('nas/deep/a.mp3'), isTrue);
    expect(p.isLost('nasty/a.mp3'), isFalse);
  });

  test('on Android the catalog decides', () async {
    expect(
      (await rootPresenceCheck(
        catalog: _Catalog(android: true),
        root: '/storage/x',
      )()).present,
      isTrue,
    );
    expect(
      (await rootPresenceCheck(
        catalog: _Catalog(android: true, reachable: false),
        root: '/storage/x',
      )()).present,
      isFalse,
    );
  });
}
