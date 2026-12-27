import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/skins/skin_files.dart';
import '../../domain/package/lyrics_spec.dart';
import '../../domain/skins/skin_store_models.dart';
import 'installed_skin_source.dart';

/// The pictures of one lyrics scene: [read] takes a bare file name. Two of the
/// same [id] read the same files.
class LyricsSceneFiles {
  const LyricsSceneFiles(this.id, this.read);

  final Object id;
  final SkinFileBytesReader read;

  @override
  bool operator ==(Object other) => other is LyricsSceneFiles && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Validated installed skin with a lyrics part.
class InstalledLyricsSkinRecord {
  const InstalledLyricsSkinRecord({
    required this.installId,
    required this.name,
    this.description = '',
    required this.spec,
    this.scene,
    required this.readPreview,
    required this.previewLight,
    required this.previewDark,
    required this.hasUpdate,
  });

  final String installId;
  final String name;
  final String description;

  /// Null when the skin cannot be read.
  final LyricsSpec? spec;

  /// Null when the skin cannot be read.
  final LyricsSceneFiles? scene;
  final SkinFileBytesReader? readPreview;
  final String? previewLight;
  final String? previewDark;
  final bool hasUpdate;
}

/// Live skin-store source of the skins with a lyrics part.
final installedLyricsSkinsSourceProvider =
    NotifierProvider<
      InstalledLyricsSkinsSourceNotifier,
      AsyncValue<List<InstalledLyricsSkinRecord>>
    >(InstalledLyricsSkinsSourceNotifier.new);

class InstalledLyricsSkinsSourceNotifier
    extends InstalledSkinsSourceNotifier<InstalledLyricsSkinRecord> {
  @override
  List<InstalledLyricsSkinRecord> records(
    List<InstalledSkinView> views, {
    required Set<String> updateIds,
    required SkinFiles files,
  }) => [
    for (final (:view, :dir, unreadable: _) in installedSkinsWithPart(
      views,
      'lyrics',
    ))
      InstalledLyricsSkinRecord(
        installId: view.installId,
        name: view.name,
        description: view.description,
        spec: dir == null ? null : view.manifest?.specOf<LyricsSpec>(),
        scene: dir == null
            ? null
            : LyricsSceneFiles((
                view.installId,
                dir,
              ), (name) => files.readAssetAt(view.installId, dir, name)),
        readPreview: dir == null
            ? null
            : (path) => files.readPreviewAt(view.installId, dir, path),
        previewLight: view.manifest?.previewPathsOf('lyrics').light,
        previewDark: view.manifest?.previewPathsOf('lyrics').dark,
        hasUpdate: updateIds.contains(view.installId),
      ),
  ];
}
