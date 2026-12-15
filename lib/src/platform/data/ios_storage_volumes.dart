import '../../foundation/path/posix_path.dart';
import '../domain/storage_volumes.dart';

/// iOS: the app's `Documents` folder is internal storage.
class IosStorageVolumes implements StorageVolumes {
  const IosStorageVolumes(this.currentDocuments);

  final String currentDocuments;

  @override
  Future<List<StorageVolume>> list() async => [_volume(currentDocuments)];

  @override
  StorageVolume volumeOf(String path) {
    return isPathInside(path, currentDocuments)
        ? _volume(currentDocuments)
        : otherVolume;
  }

  static StorageVolume _volume(String root) =>
      StorageVolume(root: root, kind: StorageVolumeKind.internal);
}
