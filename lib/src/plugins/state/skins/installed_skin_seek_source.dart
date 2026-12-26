import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/skins/skin_files.dart';
import '../../domain/package/seekbar_spec.dart';
import '../../domain/skins/skin_store_models.dart';
import 'installed_skin_source.dart';

export 'installed_skin_source.dart' show SkinFileBytesReader;

/// Validated installed seekbar skin record produced by the skin store for the
/// composition-root adapter in `lib/hilody.dart`.
class InstalledSeekbarSkinRecord {
  const InstalledSeekbarSkinRecord({
    required this.installId,
    required this.name,
    required this.version,
    required this.sha256,
    required this.revision,
    required this.author,
    required this.description,
    required this.spec,
    required this.readAsset,
    required this.readPreview,
    required this.readManifest,
    required this.unreadableReason,
    required this.previewLight,
    required this.previewDark,
    required this.hasUpdate,
  });

  final String installId;
  final String name;
  final int version;
  final String sha256;
  final int revision;
  final String? author;
  final String description;
  final SeekbarSpec? spec;
  final SkinFileBytesReader? readAsset;
  final SkinFileBytesReader? readPreview;
  final Future<Uint8List?> Function()? readManifest;
  final SkinUnreadableReason? unreadableReason;
  final String? previewLight;
  final String? previewDark;
  final bool hasUpdate;
}

/// Validates installed skin store [views] and attaches bounded,
/// symlink-refusing asset/preview readers from [files].
List<InstalledSeekbarSkinRecord> buildInstalledSeekbarSkinRecords(
  Iterable<InstalledSkinView> views, {
  required Set<String> updateIds,
  required SkinFiles files,
  Duration readTimeout = defaultSkinFileReadTimeout,
}) {
  final records = <InstalledSeekbarSkinRecord>[];
  // A broken row with no readable parts column is listed with the seek bars,
  // so it stays manageable.
  for (final (:view, :dir, :unreadable) in installedSkinsWithPart(
    views,
    'seekbar',
    also: (v) =>
        v.parts.isEmpty && v.unreadableReason == SkinUnreadableReason.broken,
  )) {
    final installId = view.installId;
    final manifest = view.manifest;

    SkinFileBytesReader? readAsset;
    SkinFileBytesReader? readPreview;
    Future<Uint8List?> Function()? readManifest;
    if (dir != null) {
      readAsset = (name) =>
          files.readAssetAt(installId, dir, name, timeout: readTimeout);
      readPreview = (relPath) =>
          files.readPreviewAt(installId, dir, relPath, timeout: readTimeout);
      readManifest = () =>
          files.readManifestAt(installId, dir, timeout: readTimeout);
    }

    records.add(
      InstalledSeekbarSkinRecord(
        installId: installId,
        name: view.name,
        version: view.version,
        sha256: view.packageSha256,
        revision: view.updatedAt,
        author: view.author.isEmpty ? null : view.author,
        description: view.description,
        spec: manifest?.seekbar,
        readAsset: readAsset,
        readPreview: readPreview,
        readManifest: readManifest,
        unreadableReason: unreadable,
        previewLight: manifest?.seekbarPreview.light,
        previewDark: manifest?.seekbarPreview.dark,
        hasUpdate: updateIds.contains(installId),
      ),
    );
  }
  return records;
}

/// Live skin-store source of validated seekbar skins.
final installedSeekbarSkinsSourceProvider =
    NotifierProvider<
      InstalledSeekbarSkinsSourceNotifier,
      AsyncValue<List<InstalledSeekbarSkinRecord>>
    >(InstalledSeekbarSkinsSourceNotifier.new);

class InstalledSeekbarSkinsSourceNotifier
    extends InstalledSkinsSourceNotifier<InstalledSeekbarSkinRecord> {
  @override
  List<InstalledSeekbarSkinRecord> records(
    List<InstalledSkinView> views, {
    required Set<String> updateIds,
    required SkinFiles files,
  }) => buildInstalledSeekbarSkinRecords(
    views,
    updateIds: updateIds,
    files: files,
  );
}
