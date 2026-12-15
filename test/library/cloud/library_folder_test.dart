import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/remote_library_folders.dart';
import 'package:kanaru/src/library/domain/cloud/library_folder_cover.dart';

import 'fixture.dart';

void main() {
  test('coverage uses opaque ids along the actual navigation trail', () {
    expect(coverOf({'x'}, 'x', []), isA<InLibrary>());
    expect(coverOf({'x'}, 'x/y', []), isA<NoCover>());
    expect(
      (coverOf({'x'}, 'unrelated', ['x', 'opaque']) as InLibraryVia).key,
      'x',
    );
    expect((coverOf({''}, 'x', []) as InLibraryVia).key, '');
    expect(coverOf({''}, '', []), isA<InLibrary>());
  });
  test('adding and undoing a parent preserves unrelated checkpoints', () async {
    final f = Fixture();
    addTearDown(f.db.close);
    final uid = await f.add();
    await f.repo.addLibraryFolder(uid, 'p/a');
    await f.repo.addLibraryFolder(uid, 'other');
    await f.db.customStatement("UPDATE source_mounts SET scan_cursor='kept'");
    final added = await f.repo.addLibraryFolder(uid, 'p') as FolderAdded;
    expect(added.receipt.absorbedChildKeys, ['p/a']);
    Future<List<String>> keys() async =>
        (await f.repo.libraryFolders(uid).first)
            .map((r) => r.folderKey)
            .toList();
    expect(await keys(), ['other', 'p']);
    expect(
      (await f.repo.addLibraryFolder(uid, 'p/b') as AlreadyCovered).byKey,
      'p',
    );
    expect(await f.repo.undoAdd(uid, added.receipt), isTrue);
    expect(await keys(), ['other', 'p/a']);
    await f.repo.removeLibraryFolder(uid, 'p/a');
    expect(await keys(), ['other']);
    expect((await f.repo.accounts.live(uid)).mount.scanCursor, 'kept');
    expect(f.scans, 4);
    expect(f.stops, 6);
  });
  test('undo from an earlier add cannot remove a re-added folder', () async {
    final f = Fixture();
    addTearDown(f.db.close);
    final uid = await f.add();
    final id = (await f.repo.accounts.live(uid)).source.id;
    // The device clock can return the same millisecond for all three writes.
    Future<FolderReceipt> add() async => (await addRemoteLibraryFolder(
      f.db,
      id,
      'a',
      'a',
      42,
    ) as FolderAdded).receipt;
    final first = await add();
    await removeRemoteLibraryFolder(f.db, id, 'a', 42);
    final second = await add();
    expect(second.folderId, first.folderId);
    expect(await revertAdd(f.db, id, first, 42), isFalse);
    expect((await liveRemoteLibraryFolders(f.db, id)).single.folderKey, 'a');
    expect(await revertAdd(f.db, id, second, 42), isTrue);
  });
  test('Subsonic rejects folder operations', () async {
    final f = Fixture();
    addTearDown(f.db.close);
    final uid = await f.add('subsonic');
    await expectLater(f.repo.libraryFolders(uid).first, throwsStateError);
    await expectLater(f.repo.addLibraryFolder(uid, ''), throwsStateError);
    await expectLater(f.repo.removeLibraryFolder(uid, ''), throwsStateError);
    expect(f.stops, 0);
  });
}
