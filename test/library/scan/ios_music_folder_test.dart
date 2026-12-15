import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/scan/ios_music_folder.dart';
import 'package:kanaru/src/library/data/scan/music_folder_writer.dart';
import 'package:kanaru/src/library/data/scan/scan_folders.dart';
import 'package:kanaru/src/platform/domain/local_audio_catalog.dart';
import 'package:kanaru/src/platform/domain/setting.dart';

import '../../support/memory_settings_store.dart';
import 'support/pipeline_fixtures.dart';

import '../../database/support/test_db.dart';

String _documents(String id, {bool private = true}) =>
    '${private ? '/private' : ''}/var/mobile/Containers/Data/Application/'
    '$id/Documents';

const _oldId = '11111111-AAAA-4AAA-8AAA-111111111111';
const _newId = '22222222-BBBB-4BBB-8BBB-222222222222';

class _Access extends MapCatalog {
  _Access() : super({});
  final requests = <int>[];
  Future<List<FolderAccess>> Function() resolve = () async => [];
  final closed = <int>[];
  Future<void> Function()? afterClose;

  @override
  Future<List<FolderAccess>> openAccess(
    List<({int id, Uint8List bookmark, String root})> folders,
  ) {
    requests.addAll(folders.map((f) => f.id));
    return resolve();
  }

  @override
  Future<void> closeAccess(int id) async {
    closed.add(id);
    await afterClose?.call();
  }
}

void main() {
  final current = _documents(_newId);
  late AppDatabase db;
  late MemorySettingsStore settings;
  late _Access catalog;
  setUp(() async {
    db = openTestDb();
    settings = MemorySettingsStore();
    catalog = _Access();
    await writeSetting(settings, lastIosDocuments, _documents(_oldId));
  });
  Future<void> prepare() => prepareIosFolders(db, current, settings, catalog);
  Future<SourceMount> mount(int id) => (db.select(
    db.sourceMounts,
  )..where((m) => m.sourceId.equals(id))).getSingle();
  Future<int> external(String root) async => (await addLocalSource(
    db,
    root: root,
    name: 'Music',
    now: 1,
    bookmark: Uint8List.fromList([1]),
  )).sourceId;

  tearDown(() => db.close());

  Future<int> folder(String root, {int tracks = 0}) async {
    await addLocalSource(db, root: root, name: 'Documents', now: 1);
    final id = (await liveScanFolders(db))
        .singleWhere((f) => f.root == root)
        .sourceId;
    for (var i = 0; i < tracks; i++) {
      await addTrack(db, id, locator: 'song$i.flac');
    }
    return id;
  }

  Future<List<(int, String)>> live() async => [
    for (final f in await liveScanFolders(db)) (f.sourceId, f.root),
  ];

  Future<Set<String>> statuses(int source) async => {
    for (final t in await (db.select(
      db.tracks,
    )..where((t) => t.sourceId.equals(source))).get())
      t.status,
  };

  for (final private in [true, false]) {
    test('a moved app folder keeps its source '
        '(${private ? '/private/var' : '/var'})', () async {
      final id = await folder(_documents(_oldId, private: private), tracks: 2);
      await prepare();
      expect(await live(), [(id, current)]);
      expect(await statuses(id), {TrackStatus.present});
    });
  }

  test('a sub-folder and the exclusion labels move along', () async {
    final id = await folder('${_documents(_oldId)}/Rock');
    await applyFolderExclusion(
      db,
      sourceId: id,
      folderKey: 'Live',
      displayPath: '${_documents(_oldId)}/Rock/Live',
      now: 2,
    );
    await prepare();
    expect(await live(), [(id, '$current/Rock')]);
    final excluded = await db.select(db.excludedFolders).getSingle();
    expect(excluded.displayPath, '$current/Rock/Live');
    expect(excluded.folderKey, 'Live');
  });

  test('inside a host app the folder follows the host', () async {
    const inner =
        'Data/Application/33333333-CCCC-4CCC-8CCC-333333333333/Documents';
    final id = await folder('${_documents(_oldId)}/$inner', tracks: 1);
    await writeSetting(
      settings,
      lastIosDocuments,
      '${_documents(_oldId)}/$inner',
    );
    final now = '$current/$inner';
    await prepareIosFolders(db, now, settings, catalog);
    expect(await live(), [(id, now)]);
    await prepareIosFolders(db, now, settings, catalog);
    expect(await live(), [(id, now)]);
  });

  test('a second run changes nothing', () async {
    await folder(_documents(_oldId), tracks: 1);
    await prepare();
    final mounts = await db.select(db.sourceMounts).get();
    final sources = await db.select(db.sources).get();
    await prepare();
    expect(await db.select(db.sourceMounts).get(), mounts);
    expect(await db.select(db.sources).get(), sources);
  });

  test('of two folders in use for one path the fuller stays', () async {
    final empty = await folder(current);
    final full = await folder(_documents(_oldId), tracks: 3);
    await prepare();
    expect(await live(), [(full, current)]);
    final gone = await (db.select(
      db.sources,
    )..where((s) => s.id.equals(empty))).getSingle();
    expect(gone.deletedAt, isNotNull);
  });

  test('a removed folder at the new path gives way to one in use', () async {
    final removed = await folder(current, tracks: 5);
    await removeLocalSource(db, removed, 2);
    final used = await folder(_documents(_oldId), tracks: 1);
    await prepare();
    expect(await live(), [(used, current)]);
    expect(await statuses(removed), {TrackStatus.hidden});
  });

  test('a database without a music folder gets Documents', () async {
    await prepare();
    expect([for (final (_, root) in await live()) root], [current]);
  });

  test('a folder the user removed is not added again', () async {
    final id = await folder(current);
    await removeLocalSource(db, id, 2);
    await prepare();
    expect(await live(), isEmpty);
  });

  test('one app id stored in both path forms becomes one folder', () async {
    final id = await folder(_documents(_oldId), tracks: 2);
    await folder(_documents(_oldId, private: false));
    await prepare();
    expect(await live(), [(id, current)]);
  });

  test('without a previous path no root is guessed', () async {
    settings = MemorySettingsStore();
    final id = await folder(_documents(_oldId));
    await prepare();
    expect(await live(), [(id, _documents(_oldId))]);
    expect(readSetting(settings, lastIosDocuments), current);
  });

  test(
    'only our previous Documents moves, including removed sources',
    () async {
      final old = _documents(_oldId);
      final other = _documents('33333333-CCCC-4CCC-8CCC-333333333333');
      final own = await folder('$old/X');
      await removeLocalSource(db, own, 2);
      final protected = await external('$old/Scoped');
      final roots = <int, String>{};
      for (final path in [
        '$other/Music',
        '$other/Removed',
        '$other/Scoped',
        '$other/Gone',
        '${old}2',
      ]) {
        final id = path.endsWith('Scoped') || path.endsWith('Gone')
            ? await external(path)
            : await folder(path);
        roots[id] = path;
        await applyFolderExclusion(
          db,
          sourceId: id,
          folderKey: 'sub',
          displayPath: '$path/sub',
          now: 2,
        );
        if (path.endsWith('Removed') || path.endsWith('Gone')) {
          await removeLocalSource(db, id, 3);
        }
      }
      await prepare();
      expect((await mount(own)).root, '$current/X');
      expect((await mount(protected)).root, '$old/Scoped');
      for (final e in roots.entries) {
        expect((await mount(e.key)).root, e.value);
      }
      for (final label in await db.select(db.excludedFolders).get()) {
        expect(label.displayPath, '${roots[label.sourceId]}/sub');
      }
      expect(
        catalog.requests,
        unorderedEquals([protected, roots.keys.elementAt(2)]),
      );
    },
  );

  test(
    'external root alone stays, stale bookmark and label follow a swap',
    () async {
      final a = await external('/a');
      final b = await external('/b');
      await applyFolderExclusion(
        db,
        sourceId: a,
        folderKey: 'sub',
        displayPath: '/a/sub',
        now: 2,
      );
      catalog.resolve = () async => [
        FolderAccess(
          id: a,
          ok: true,
          path: '/b',
          bookmark: Uint8List.fromList([2]),
        ),
        FolderAccess(id: b, ok: true, path: '/a'),
      ];
      await prepare();
      expect(await live(), [(b, '/a'), (a, '/b')]);
      expect((await mount(a)).bookmark, [2]);
      expect(
        (await db.select(db.excludedFolders).getSingle()).displayPath,
        '/b/sub',
      );
      expect(catalog.closed, isEmpty);
    },
  );

  test('live conflicts close after commit and removed owners yield', () async {
    final gone = await folder('/gone');
    await removeLocalSource(db, gone, 2);
    final a = await external('/a');
    final b = await external('/b');
    final c = await external('/c');
    await folder('/taken');
    catalog.resolve = () async => [
      FolderAccess(id: a, ok: true, path: '/gone'),
      FolderAccess(id: b, ok: true, path: '/taken'),
      FolderAccess(id: c, ok: true, path: '$current/Music'),
    ];
    final observed = <String?>[];
    catalog.afterClose = () async {
      observed.add((await mount(a)).root);
      observed.add((await mount(gone)).root);
    };
    await prepare();
    expect(observed, ['/gone', null]);
    expect((await mount(b)).root, '/b');
    expect(catalog.closed, [b]);
    expect((await mount(c)).root, '$current/Music');
    expect((await mount(c)).bookmark, isNull);
  });

  test('a failed move rolls back bookmark renewal too', () async {
    final a = await external('/a');
    await db.customStatement('DROP TABLE excluded_folders');
    catalog.resolve = () async => [
      FolderAccess(
        id: a,
        ok: true,
        path: '/b',
        bookmark: Uint8List.fromList([2]),
      ),
    ];
    await prepare();
    expect((await mount(a)).root, '/a');
    expect((await mount(a)).bookmark, [1]);
  });

  test(
    'a scan retries a failed startup grant and saves the new location',
    () async {
      final id = await external('/old');
      catalog.resolve = () async => [FolderAccess(id: id, ok: false)];
      await prepare();
      expect((await mount(id)).bookmark, [1]);
      catalog.resolve = () async => [
        FolderAccess(
          id: id,
          ok: true,
          path: '/new',
          bookmark: Uint8List.fromList([2]),
        ),
      ];
      await reopenIosFolders(db, current, catalog);
      expect(catalog.requests, [id, id]);
      expect(await live(), [(id, '/new')]);
      expect((await mount(id)).bookmark, [2]);
    },
  );

  test('channel failure and timeout preserve a single external root', () async {
    final id = await external('/external');
    catalog.resolve = () async => throw StateError('channel');
    await prepare();
    catalog.resolve = () => Completer<List<FolderAccess>>().future;
    await prepare().timeout(const Duration(seconds: 7));
    expect(await live(), [(id, '/external')]);
    expect(catalog.requests, [id, id]);
  });

  test('a failure does not stop the start', () async {
    await db.customStatement('DROP TABLE excluded_folders');
    final id = await folder(_documents(_oldId));
    await prepare();
    // Rolled back as a whole.
    expect(await live(), [(id, _documents(_oldId))]);
  });
}
