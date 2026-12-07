import '../domain/storage_volumes.dart';
import 'ios_documents.dart';

/// iOS: the app's `Documents` folder is the one volume, shown as the internal
/// storage. It is recognised by its path, so no lookup has to run first.
class IosStorageVolumes implements StorageVolumes {
  const IosStorageVolumes({this.documentsPath = iosDocumentsPath});

  final Future<String> Function() documentsPath;

  @override
  Future<List<StorageVolume>> list() async => [_volume(await documentsPath())];

  @override
  StorageVolume volumeOf(String path) {
    final root = iosDocumentsOf(path);
    return root == null ? otherVolume : _volume(root);
  }

  static StorageVolume _volume(String root) =>
      StorageVolume(root: root, kind: StorageVolumeKind.internal);
}
