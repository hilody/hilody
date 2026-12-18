import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/ui/cloud/folder_cloud_picker_source.dart';
import 'package:hilody/src/storage/domain/cloud/cloud_folder.dart';

import '../../../library/cloud/fixture.dart';

class _Folders extends Fixture {
  _Folders(this.music);
  final String music;
  final calls = <String>[];
  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async {
    calls.add('$folderId:$pageToken');
    return Ok(switch ((folderId, pageToken)) {
      (null, null) => const CloudFolderPage(
        folders: [CloudFolder(id: 'x', name: 'Other')],
        nextPageToken: 'more',
      ),
      (null, 'more') => CloudFolderPage(
        folders: [CloudFolder(id: 'opaque/17', name: music)],
      ),
      ('opaque/17', _) => const CloudFolderPage(
        folders: [CloudFolder(id: '42', name: 'Albums')],
      ),
      _ => const CloudFolderPage(folders: []),
    });
  }
}

void main() {
  for (final music in ['Music', 'Nhạc']) {
    test(
      'opens $music on page two and follows visited IDs back to root',
      () async {
        final f = _Folders(music);
        addTearDown(f.db.close);
        final source = FolderCloudPickerSource(
          'Home',
          () async => f,
          rootLabel: 'Thư mục gốc',
        );
        final start = await source.level(null, cancelled: () => false);
        expect(f.calls, ['null:null', 'null:more', 'opaque/17:null']);
        expect(start.title, music);
        expect(start.parentPath, 'Home');
        expect(start.entries.single.detail, isNull);
        final child = await source.level('42', cancelled: () => false);
        expect(child.parentId, 'opaque/17');
        expect(child.trail.map((c) => c.id), ['', 'opaque/17']);
        expect(child.fullPath, 'Home › $music › Albums');
        final root = await source.level('', cancelled: () => false);
        expect(root.title, 'Home');
        expect(root.parentId, isNull);
        expect(root.trail, isEmpty);
        expect(root.parentPath, 'Thư mục gốc');
        expect(
          (await source.level('unknown', cancelled: () => false)).title,
          'Home',
        );
      },
    );
  }
}
