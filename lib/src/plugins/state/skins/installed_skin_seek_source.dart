import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../data/skins/skin_files.dart';
import '../../data/store/plugin_store_rules.dart' show isPackageDirShape;
import '../../domain/package/seekbar_spec.dart';
import '../../domain/skins/skin_install_id.dart';
import '../../domain/skins/skin_store_models.dart';
import 'skin_store_providers.dart';
import 'skin_views_provider.dart';

final _log = Logger('skin_seek_source');

/// Bounded, symlink-refusing file reader bound to one installed skin folder.
typedef SkinFileBytesReader = Future<Uint8List?> Function(String name);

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
///
/// Enforces [isSkinInstallIdShape] and [isPackageDirShape] inside the `plugins`
/// module so no other module needs to import `plugins/data/`.
List<InstalledSeekbarSkinRecord> buildInstalledSeekbarSkinRecords(
  Iterable<InstalledSkinView> views, {
  required Set<String> updateIds,
  required SkinFiles files,
  Duration readTimeout = defaultSkinFileReadTimeout,
}) {
  final records = <InstalledSeekbarSkinRecord>[];
  for (final view in views) {
    final installId = view.installId;
    if (!isSkinInstallIdShape(installId)) {
      _log.warning('Refused installed skin with invalid install id shape');
      continue;
    }
    final isSeekbar =
        view.parts.contains('seekbar') ||
        (view.parts.isEmpty &&
            view.unreadableReason == SkinUnreadableReason.broken);
    if (!isSeekbar) continue;

    final packageDir = view.packageDir;
    final validDir = packageDir != null && isPackageDirShape(packageDir);
    final manifest = view.manifest;
    final unreadableReason = switch (view.unreadableReason) {
      final reason? => reason,
      null when manifest?.seekbar == null || !validDir =>
        SkinUnreadableReason.broken,
      null => null,
    };

    SkinFileBytesReader? readAsset;
    SkinFileBytesReader? readPreview;
    Future<Uint8List?> Function()? readManifest;
    if (unreadableReason == null && validDir) {
      final dir = packageDir;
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
        unreadableReason: unreadableReason,
        previewLight: manifest?.seekbarPreview.light,
        previewDark: manifest?.seekbarPreview.dark,
        hasUpdate: updateIds.contains(installId),
      ),
    );
  }
  return records;
}

/// Live skin-store source of validated seekbar skins.
///
/// Retains the last settled list across refreshes (loading states) and stream
/// errors so Now Playing and the seek bar settings page keep showing the last
/// good skin instead of flashing empty or falling back to Bars. Only surfaces
/// loading/error when no settled value has ever arrived.
final installedSeekbarSkinsSourceProvider =
    NotifierProvider<
      InstalledSeekbarSkinsSourceNotifier,
      AsyncValue<List<InstalledSeekbarSkinRecord>>
    >(InstalledSeekbarSkinsSourceNotifier.new);

class InstalledSeekbarSkinsSourceNotifier
    extends Notifier<AsyncValue<List<InstalledSeekbarSkinRecord>>> {
  List<InstalledSeekbarSkinRecord>? _last;
  Set<String> _lastUpdateIds = const {};
  Object? _lastLoggedError;
  StackTrace? _lastLoggedStackTrace;

  @override
  AsyncValue<List<InstalledSeekbarSkinRecord>> build() {
    final installed = ref.watch(installedSkinsProvider);
    final updates = ref.watch(skinUpdatesProvider);
    final files = ref.watch(skinFilesProvider);

    if (updates.hasValue && !updates.hasError) {
      _lastUpdateIds = {for (final u in updates.requireValue) u.row.installId};
    }

    if (installed.hasError) {
      final error = installed.error!;
      final stackTrace = installed.stackTrace!;
      if (!identical(error, _lastLoggedError) ||
          !identical(stackTrace, _lastLoggedStackTrace)) {
        _lastLoggedError = error;
        _lastLoggedStackTrace = stackTrace;
        final last = _last;
        _log.warning(
          last != null
              ? 'Installed skins stream error (keeping last good value): '
                    '${error.runtimeType}'
              : 'Installed skins stream error: ${error.runtimeType}',
          error,
          stackTrace,
        );
      }
      final last = _last;
      if (last != null) return AsyncData(last);
      return AsyncError(error, stackTrace);
    }
    _lastLoggedError = null;
    _lastLoggedStackTrace = null;
    if (!installed.hasValue || installed.isLoading) {
      final last = _last;
      if (last != null) return AsyncData(last);
      if (!installed.hasValue) return const AsyncLoading();
    }

    final records = buildInstalledSeekbarSkinRecords(
      installed.requireValue,
      updateIds: _lastUpdateIds,
      files: files,
    );
    return AsyncData(_last = records);
  }
}
