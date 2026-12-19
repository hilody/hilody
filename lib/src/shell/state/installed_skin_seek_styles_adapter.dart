import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../playback/domain/plugin_seek_style.dart';
import '../../playback/domain/skin_seek_style.dart';
import '../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../plugins/data/skins/skin_files.dart';
import '../../plugins/data/store/plugin_store_rules.dart'
    show isPackageDirShape;
import '../../plugins/domain/skins/skin_install_id.dart';
import '../../plugins/domain/skins/skin_store_models.dart';
import '../../plugins/state/skins/skin_store_providers.dart';
import '../../plugins/state/skins/skin_views_provider.dart';

final _log = Logger('skin_seek_adapter');

/// Maps installed skin store views into playback [InstalledSkinSeekStyles]
/// without letting `playback/` depend on `plugins/`.
///
/// Enforces [isSkinInstallIdShape] and [isPackageDirShape] before attaching
/// bounded, symlink-refusing asset/preview readers from [SkinFiles].
InstalledSkinSeekStyles buildInstalledSkinSeekStyles(
  Iterable<InstalledSkinView> views, {
  required Set<String> updateIds,
  required SkinFiles files,
  Duration readTimeout = defaultSkinFileReadTimeout,
}) {
  final styles = <InstalledSkinSeekStyle>[];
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
    final unreadable = switch (view.unreadableReason) {
      SkinUnreadableReason.broken => UnreadableReason.broken,
      SkinUnreadableReason.packageMissing => UnreadableReason.packageMissing,
      SkinUnreadableReason.reinstallFromFile =>
        UnreadableReason.reinstallFromFile,
      null when manifest == null || !validDir => UnreadableReason.broken,
      null => null,
    };

    SkinAssetReader? readAsset;
    SkinAssetReader? readPreview;
    if (unreadable == null && validDir) {
      final dir = packageDir;
      readAsset = (name) =>
          files.readAssetAt(installId, dir, name, timeout: readTimeout);
      readPreview = (relPath) =>
          files.readPreviewAt(installId, dir, relPath, timeout: readTimeout);
    }

    styles.add(
      InstalledSkinSeekStyle(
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
        unreadable: unreadable,
        previewLight: manifest?.seekbarPreview.light,
        previewDark: manifest?.seekbarPreview.dark,
        hasUpdate: updateIds.contains(installId),
      ),
    );
  }
  return InstalledSkinSeekStyles(styles);
}

/// Live adapter overriding [installedSkinSeekStylesProvider] with the phase 3
/// skin store (`installedSkinsProvider`, `skinUpdatesProvider`,
/// `skinFilesProvider`).
///
/// Retains the last settled list across refreshes (loading states) so Now
/// Playing and the seek bar settings page never flash empty.
class InstalledSkinSeekStylesAdapter extends InstalledSkinSeekStylesNotifier {
  InstalledSkinSeekStyles? _last;
  Set<String> _lastUpdateIds = const {};

  @override
  AsyncValue<InstalledSkinSeekStyles> build() {
    final installed = ref.watch(installedSkinsProvider);
    final updates = ref.watch(skinUpdatesProvider);
    final files = ref.watch(skinFilesProvider);

    if (updates.hasValue && !updates.hasError) {
      _lastUpdateIds = {for (final u in updates.requireValue) u.row.installId};
    }

    if (installed.hasError) {
      return AsyncError(installed.error!, installed.stackTrace!);
    }
    if (!installed.hasValue || installed.isLoading) {
      final last = _last;
      if (last != null) return AsyncData(last);
      if (!installed.hasValue) return const AsyncLoading();
    }

    final styles = buildInstalledSkinSeekStyles(
      installed.requireValue,
      updateIds: _lastUpdateIds,
      files: files,
    );
    return AsyncData(_last = styles);
  }
}

/// Composition-root override wiring [installedSkinSeekStylesProvider] to the
/// live skin store.
final installedSkinSeekStylesOverride = installedSkinSeekStylesProvider
    .overrideWith(InstalledSkinSeekStylesAdapter.new);
