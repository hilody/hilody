import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../lyrics/state/lyrics_scene_provider.dart';
import '../../../playback/domain/seek_style_draw.dart';
import '../../../playback/domain/seek_style_resolver.dart';
import '../../../playback/domain/seek_style_tuning.dart';
import '../../../playback/domain/skin_seek_style.dart';
import '../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../playback/state/seek_skin_providers.dart' as playback_skin;
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/domain/package/skin_warning.dart';
import '../../../plugins/domain/skins/skin_manifest.dart';
import '../../../plugins/domain/skins/skin_package.dart';
import '../../../plugins/domain/skins/skin_store_models.dart';
import '../../../plugins/state/skins/installed_skin_lyrics_source.dart';
import '../../../plugins/state/skins/skin_ops.dart' show isHilodySkinRepo;
import '../../../plugins/state/skins/skin_views_provider.dart';
import '../parts/skin_part_preview.dart';
import '../parts/skin_part_screen.dart';
import '../preview/skin_preview_capture.dart';
import '../preview/skin_preview_target.dart';

/// Resolved state for `SkinPreviewPage`, combining store metadata with the
/// live `installedSkinSeekStylesProvider` runtime style (never hand-built from
/// `InstalledSkinView`) or an in-memory held package.
class SkinPreviewViewData {
  const SkinPreviewViewData({
    required this.installId,
    this.skinId,
    required this.isInstalled,
    required this.inUse,
    required this.hasUpdate,
    required this.name,
    required this.author,
    required this.description,
    required this.warnings,
    this.updateVersion,
    this.version,
    this.size,
    this.externalRepoName,
    this.fileName,
    this.draw,
    this.decoded,
    this.partPreview,
    this.part = 'seekbar',
    this.broken = false,
    this.set = const [],
    this.partsInUse = const {},
  });

  /// The parts of a package with more than one; empty otherwise.
  final List<String> set;

  /// Which of [set] are in use.
  final Set<String> partsInUse;

  bool get wholeInUse => set.isNotEmpty && set.every(partsInUse.contains);

  /// Shown instead of the seek bar; [draw] is then the seek bar of the same
  /// package, shown under it.
  final SkinPartPreview? partPreview;

  /// The pictures of the part cannot be decoded.
  final bool broken;

  /// There is something to show and use.
  bool get drawable => !broken && (draw != null || partPreview != null);

  /// The part the page is about: what "only" takes.
  final String part;

  final String? installId;

  /// Slug `id` from `skin.json` (used for suggested export file names).
  final String? skinId;
  final bool isInstalled;
  final bool inUse;
  final bool hasUpdate;
  final int? updateVersion;
  final String name;
  final String author;
  final String description;
  final int? version;
  final int? size;
  final String? externalRepoName;
  final String? fileName;
  final SkinWarnings warnings;
  final SeekStyleDraw? draw;
  final AsyncValue<playback_skin.DecodedSkin>? decoded;
}

/// Family key for [skinPreviewViewProvider].
class SkinPreviewInput {
  const SkinPreviewInput({
    required this.target,
    required this.dpr,
    this.installedIdAfterInstall,
    this.previewPackage,
    this.previewInstallId,
    this.packageDecodeKey,
  });

  final SkinPreviewTarget target;
  final double dpr;
  final String? installedIdAfterInstall;
  final SkinPackage? previewPackage;
  final String? previewInstallId;
  final playback_skin.HeldSkinPackage? packageDecodeKey;

  String? get installedId {
    if (installedIdAfterInstall != null) return installedIdAfterInstall;
    return switch (target) {
      InstalledSkinPreviewTarget(:final installId) => installId,
      CatalogSkinPreviewTarget(:final item) =>
        item.installed != null ? item.installId : null,
      FileSkinPreviewTarget() => null,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is SkinPreviewInput &&
      other.target == target &&
      other.dpr == dpr &&
      other.installedIdAfterInstall == installedIdAfterInstall &&
      identical(other.previewPackage, previewPackage) &&
      other.previewInstallId == previewInstallId &&
      identical(other.packageDecodeKey, packageDecodeKey);

  @override
  int get hashCode => Object.hash(
    target,
    dpr,
    installedIdAfterInstall,
    identityHashCode(previewPackage),
    previewInstallId,
    identityHashCode(packageDecodeKey),
  );
}

/// Derives [SkinPreviewViewData] for `SkinPreviewPage`.
///
/// Installed skins read their drawable style and asset reader exclusively from
/// [installedSkinSeekStylesProvider] (with [skinDecodeFailuresProvider]
/// applied). While a newly installed catalog/file skin is transitioning to the
/// installed list, the in-memory `previewPackage` bridges the frame cleanly.
final skinPreviewViewProvider = Provider.autoDispose
    .family<SkinPreviewViewData, SkinPreviewInput>((ref, input) {
      final installedId = input.installedId;
      return installedId != null
          ? _resolveInstalled(ref, input, installedId: installedId)
          : _resolveUninstalled(ref, input);
    });

/// The parts of a package with more than one, in the order of their screens.
List<String> _setOf(SkinManifest? manifest) {
  final parts = [
    for (final part in skinPartScreens)
      if (manifest?.parts[part.name] != null) part.name,
  ];
  return parts.length > 1 ? parts : const [];
}

/// The part of [manifest] the page is about: [wanted] when the package has it,
/// else the one on the stage, which [preview] names unless the seek bar is it.
/// A package without a seek bar is about [preview] even when it cannot show.
String _partOf(
  SkinManifest? manifest,
  String? wanted,
  SkinPartPreview? preview, {
  required bool broken,
}) {
  if (wanted != null && manifest?.parts[wanted] != null) return wanted;
  if (broken && manifest?.seekbar != null) return 'seekbar';
  return preview?.part ?? 'seekbar';
}

/// Whether the pictures [files] read have failed to decode.
bool _sceneFailed(Ref ref, LyricsSceneFiles? files) =>
    files != null &&
    ref.watch(
      lyricsSceneFailuresProvider.select((failed) => failed.contains(files.id)),
    );

/// The pictures of a scene in a package that is not installed.
LyricsSceneFiles heldSceneFiles(SkinPackage package) =>
    LyricsSceneFiles(package, (name) async => package.assets[name]);

SeekStyleDraw _drawFromPackage(String installId, SkinPackage package) {
  final m = package.manifest;
  final style = InstalledSkinSeekStyle(
    installId: installId,
    name: m.name,
    version: m.version,
    sha256: package.sha256,
    revision: 0,
    author: m.author,
    description: m.description,
    spec: seekbarSpecForPreview(m),
  );
  return seekStyleDrawOf(DrawnSkin(style), SeekStyleTuning.empty);
}

SkinPreviewViewData _resolveInstalled(
  Ref ref,
  SkinPreviewInput input, {
  required String installedId,
}) {
  final storeItems = ref.watch(skinStoreItemsProvider).value ?? const [];
  final storeItem = storeItems
      .where((i) => i.installId == installedId)
      .firstOrNull;
  final installedList = ref.watch(installedSkinsProvider).value ?? const [];
  final installedView =
      storeItem?.installed ??
      installedList.where((v) => v.installId == installedId).firstOrNull;
  final failures = ref.watch(skinDecodeFailuresProvider);
  final runtimeStyle = ref
      .watch(
        installedSkinSeekStylesProvider.select(
          (s) => s.value?.byId[installedId],
        ),
      )
      ?.applyingFailures(failures);

  final heldPackage = input.previewPackage;
  final manifest = installedView?.manifest ?? heldPackage?.manifest;

  SeekStyleDraw? draw;
  AsyncValue<playback_skin.DecodedSkin>? decoded;
  if (runtimeStyle != null) {
    if (runtimeStyle.isReadable) {
      draw = seekStyleDrawOf(DrawnSkin(runtimeStyle), SeekStyleTuning.empty);
      decoded = ref.watch(
        playback_skin.seekSkinStyleProvider(
          playback_skin.seekSkinStyleKey(runtimeStyle, input.dpr),
        ),
      );
    }
  } else if (heldPackage != null &&
      heldPackage.manifest.seekbar != null &&
      input.packageDecodeKey != null) {
    draw = _drawFromPackage(installedId, heldPackage);
    decoded = ref.watch(
      playback_skin.packageSkinProvider(input.packageDecodeKey!),
    );
  }

  // The other kinds have no files to read.
  final spec = manifest?.specOf<LyricsSpec>();
  final files =
      spec?.scene == null && spec?.code == null && spec?.dialog == null
      ? null
      : ref.watch(
              installedLyricsSkinsSourceProvider.select(
                (s) => s.value
                    ?.where((r) => r.installId == installedId)
                    .firstOrNull
                    ?.scene,
              ),
            ) ??
            (heldPackage == null ? null : heldSceneFiles(heldPackage));
  final shown = skinPartPreviewOf(manifest, files: files);
  final broken = shown?.part == 'lyrics' && _sceneFailed(ref, files);
  // A skin that cannot be read has nothing to show or use.
  final partPreview = installedView?.unreadableReason == null && !broken
      ? shown
      : null;

  final part = _partOf(
    manifest,
    input.target.part,
    shown,
    broken: partPreview == null,
  );

  final repoUrl = storeItem?.sourceRepoUrl ?? installedView?.repoUrl;
  final externalRepo =
      storeItem?.sourceRepoName != null && !isHilodySkinRepo(repoUrl)
      ? storeItem!.sourceRepoName
      : null;
  final hasUpdate =
      storeItem?.state == SkinStoreItemState.updateAvailable ||
      (runtimeStyle?.hasUpdate ?? false);

  return SkinPreviewViewData(
    installId: installedId,
    skinId: manifest?.id ?? installedView?.id ?? storeItem?.id,
    isInstalled: true,
    inUse: ref.watch(skinInUseProvider((part: part, installId: installedId))),
    part: part,
    partPreview: partPreview,
    broken: broken,
    set: _setOf(manifest),
    partsInUse: {
      for (final part in _setOf(manifest))
        if (ref.watch(skinInUseProvider((part: part, installId: installedId))))
          part,
    },
    hasUpdate: hasUpdate,
    updateVersion: hasUpdate ? storeItem?.version : null,
    name:
        storeItem?.name ??
        installedView?.name ??
        runtimeStyle?.name ??
        manifest?.name ??
        installedId,
    author:
        storeItem?.author ??
        installedView?.author ??
        runtimeStyle?.author ??
        manifest?.author ??
        '',
    description:
        storeItem?.description ??
        installedView?.description ??
        runtimeStyle?.description ??
        manifest?.description ??
        '',
    version:
        installedView?.version ??
        storeItem?.installedVersion ??
        runtimeStyle?.version ??
        manifest?.version,
    size: installedView?.size ?? storeItem?.size ?? heldPackage?.size,
    externalRepoName: externalRepo,
    warnings:
        installedView?.warnings ?? heldPackage?.warnings ?? SkinWarnings.empty,
    draw: draw,
    decoded: decoded,
  );
}

SkinPreviewViewData _resolveUninstalled(Ref ref, SkinPreviewInput input) {
  final previewPackage = input.previewPackage;
  final previewInstallId = input.previewInstallId;
  final SkinManifest? manifest = previewPackage?.manifest;
  SeekStyleDraw? draw;
  AsyncValue<playback_skin.DecodedSkin>? decoded;
  final files = previewPackage == null ? null : heldSceneFiles(previewPackage);
  final shown = skinPartPreviewOf(manifest, files: files);
  final broken =
      manifest?.specOf<LyricsSpec>()?.scene != null &&
      shown?.part == 'lyrics' &&
      _sceneFailed(ref, files);
  final partPreview = broken ? null : shown;
  final part = _partOf(manifest, input.target.part, shown, broken: broken);
  if (previewPackage != null &&
      manifest != null &&
      (shown == null || manifest.seekbar != null) &&
      input.packageDecodeKey != null) {
    draw = _drawFromPackage(previewInstallId ?? '', previewPackage);
    decoded = ref.watch(
      playback_skin.packageSkinProvider(input.packageDecodeKey!),
    );
  }

  return switch (input.target) {
    FileSkinPreviewTarget(:final document) => SkinPreviewViewData(
      installId: previewInstallId,
      skinId: manifest?.id,
      isInstalled: false,
      inUse: false,
      hasUpdate: false,
      name: manifest?.name ?? document.name,
      author: manifest?.author ?? '',
      description: manifest?.description ?? '',
      version: manifest?.version,
      size: previewPackage?.size,
      fileName: document.name,
      warnings: previewPackage?.warnings ?? SkinWarnings.empty,
      draw: draw,
      decoded: decoded,
      part: part,
      partPreview: partPreview,
      broken: broken,
      set: _setOf(manifest),
    ),
    CatalogSkinPreviewTarget(:final item) => SkinPreviewViewData(
      installId: previewInstallId ?? item.installId,
      skinId: manifest?.id ?? item.id,
      isInstalled: false,
      inUse: false,
      hasUpdate: false,
      name: manifest?.name ?? item.name,
      author: manifest?.author ?? item.author,
      description: manifest?.description ?? item.description,
      version: manifest?.version ?? item.version,
      size: previewPackage?.size ?? item.size,
      externalRepoName:
          item.sourceRepoName != null && !isHilodySkinRepo(item.sourceRepoUrl)
          ? item.sourceRepoName
          : null,
      warnings: previewPackage?.warnings ?? SkinWarnings.empty,
      draw: draw,
      decoded: decoded,
      part: part,
      partPreview: partPreview,
      broken: broken,
      set: _setOf(manifest),
    ),
    InstalledSkinPreviewTarget(:final installId) => SkinPreviewViewData(
      installId: installId,
      isInstalled: true,
      inUse: false,
      hasUpdate: false,
      name: installId,
      author: '',
      description: '',
      warnings: SkinWarnings.empty,
    ),
  };
}
