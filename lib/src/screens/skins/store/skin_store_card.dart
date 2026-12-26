import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/async/download_progress.dart';
import '../../../foundation/format/size_text.dart';
import '../../../library/ui/downloads/download_status.dart';
import '../../../plugins/domain/package/image_header.dart';
import '../../../plugins/domain/skins/skin_parts.dart';
import '../../../plugins/domain/skins/skin_store_models.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../../../plugins/state/skins/skin_services_provider.dart';
import '../../../plugins/state/skins/skin_store_providers.dart';
import '../parts/skin_part_screen.dart';

/// Height-to-width ratio of a seek bar preview image (800 × 320 = 5:2).
const double skinPreviewTileAspect = 2 / 5;

/// Selected card border width, matching `KSeekStyleCard`.
const double _inUseBorderWidth = 2;

/// Diameter of the in-use check badge, matching `KSeekStyleCard`'s corner mark.
const double _inUseBadgeSize = 22;

/// Estimated unscaled line heights of `titleSmall` and `bodySmall` with Nunito
/// metrics, used so 200 % text never overflows the grid tile.
const double _cardTitleLineHeight = 22;
const double _cardBodyLineHeight = 18;

/// Fallback font sizes for skeleton bars when a theme omits `textTheme` sizes.
const double _placeholderTitleFontSize = 14;
const double _placeholderBodyFontSize = 12;

/// Vertical space below the 5:2 preview tile in a [SkinStoreCard], scaled with
/// the user's text scale so 200 % text never overflows.
double skinStoreCardFooterExtent(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  // Top pad (8) + bottom pad (12) + image-to-text gap (8) + 3 lines + buffer.
  return KSpace.x2 +
      KSpace.x3 +
      KSpace.x2 +
      scaler.scale(_cardTitleLineHeight + 2 * _cardBodyLineHeight) +
      KSpace.x3;
}

/// One card in the skin store grid: static 5:2 preview image on top, three
/// text lines (name · "Đang dùng" / author, "Từ {repo}" for non-Hilody repos ·
/// package size) and one icon action right of the text (⬆ Cập nhật / 🗑 Gỡ /
/// ⬇ Cài, ↻ after a failed update, the progress ring while one runs; the status
/// or the error then takes the two lines under the name). In-use cards draw a
/// 2 px `primary` border and a ✓ badge.
class SkinStoreCard extends ConsumerStatefulWidget {
  const SkinStoreCard({
    super.key,
    required this.item,
    required this.inUse,
    required this.onTap,
    required this.onAction,
    required this.onCancel,
    this.progress,
    this.error,
    this.part = 'seekbar',
  });

  /// The part whose picture the card shows.
  final String part;

  final SkinStoreItem item;
  final bool inUse;

  /// The running update, null when none runs.
  final DownloadProgress? progress;

  /// Why the last update failed; shown while an update is still offered.
  final String? error;

  /// Cancels the running update.
  final VoidCallback onCancel;

  /// Tapping the card opens Xem thử.
  final VoidCallback onTap;

  /// Tapping the trailing icon button: update in place, remove confirm, or
  /// open Xem thử for install.
  final VoidCallback onAction;

  @override
  ConsumerState<SkinStoreCard> createState() => _SkinStoreCardState();
}

class _SkinStoreCardState extends ConsumerState<SkinStoreCard> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final item = widget.item;
    final inUse = widget.inUse;
    final externalRepo =
        item.sourceRepoName != null && !isHilodySkinRepo(item.sourceRepoUrl)
        ? item.sourceRepoName!
        : null;
    final progress = widget.progress;
    final error =
        progress == null && item.state == SkinStoreItemState.updateAvailable
        ? widget.error
        : null;
    final sizeText = item.size != null
        ? formatBytes(item.size!, l10n.localeName)
        : '';

    final String line2;
    final bool line2Primary;
    final String line3;
    if (inUse) {
      line2 = l10n.skinsInUse;
      line2Primary = true;
      line3 = externalRepo != null
          ? (sizeText.isNotEmpty
                ? '${l10n.skinsFromRepo(externalRepo)} · $sizeText'
                : l10n.skinsFromRepo(externalRepo))
          : sizeText;
    } else {
      line2Primary = false;
      if (externalRepo != null) {
        final fromRepo = l10n.skinsFromRepo(externalRepo);
        line2 = item.author.trim().isNotEmpty
            ? '${item.author.trim()} · $fromRepo'
            : fromRepo;
      } else {
        line2 = item.author.trim();
      }
      line3 = sizeText;
    }
    final bothParts = skinPartScreens.every(
      (p) => isDrawableSkinPart(p.name) && item.parts.contains(p.name),
    );
    final shownLine2 = !inUse && bothParts
        ? [l10n.skinsBothParts, if (line2.isNotEmpty) line2].join(' · ')
        : line2;

    final stateLabel = inUse
        ? l10n.skinsInUse
        : switch (item.state) {
            SkinStoreItemState.updateAvailable => l10n.skinsStateUpdatable,
            SkinStoreItemState.installed => l10n.skinsStateInstalled,
            SkinStoreItemState.notInstalled ||
            SkinStoreItemState.needsNewerApp => l10n.skinsStateNotInstalled,
          };

    final bg = Color.alphaBlend(
      scheme.onSurface.withValues(alpha: _hovered ? 0.08 : 0.0),
      scheme.surfaceContainerLow,
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: bg,
              shape: KShape.of(
                KRadius.lg,
                side: inUse
                    ? BorderSide(
                        color: scheme.primary,
                        width: _inUseBorderWidth,
                      )
                    : BorderSide.none,
              ),
            ),
            child: ClipRRect(
              borderRadius: KRadius.lg,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Semantics(
                      container: true,
                      button: true,
                      selected: inUse,
                      label: l10n.skinsCardSemantics(item.name, stateLabel),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          onTap: widget.onTap,
                          onFocusChange: (f) => setState(() => _focused = f),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              KSpace.x2,
                              KSpace.x2,
                              KSpace.x2,
                              KSpace.x3,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                AspectRatio(
                                  aspectRatio: 1 / skinPreviewTileAspect,
                                  child: _SkinStorePreviewPicture(
                                    item: item,
                                    part: widget.part,
                                  ),
                                ),
                                const KGap(KSpace.x2),
                                Expanded(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: Padding(
                                          padding:
                                              const EdgeInsetsDirectional.only(
                                                start: KSpace.x1,
                                              ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              ExcludeSemantics(
                                                child: Text(
                                                  item.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: text.titleSmall
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                ),
                                              ),
                                              if (progress != null ||
                                                  error != null)
                                                // Its own node: not part of
                                                // the card's label.
                                                Semantics(
                                                  container: true,
                                                  child: _status(
                                                    context,
                                                    progress,
                                                    error,
                                                  ),
                                                )
                                              else
                                                ExcludeSemantics(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        shownLine2,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: text.bodySmall
                                                            ?.copyWith(
                                                              color:
                                                                  line2Primary
                                                                  ? scheme
                                                                        .primary
                                                                  : scheme
                                                                        .onSurfaceVariant,
                                                              fontWeight:
                                                                  line2Primary
                                                                  ? FontWeight
                                                                        .w700
                                                                  : null,
                                                            ),
                                                      ),
                                                      Text(
                                                        line3,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: text.bodySmall
                                                            ?.copyWith(
                                                              color: scheme
                                                                  .onSurfaceVariant,
                                                            ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      _actionButton(l10n, error != null),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (inUse)
          PositionedDirectional(
            top: KSpace.x3,
            end: KSpace.x3,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox.square(
                    dimension: _inUseBadgeSize,
                    child: Icon(
                      KIcons.check,
                      size: KIconSize.xs,
                      color: scheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: IgnorePointer(
            child: KFocusRing(
              focused: _focused,
              radius: KRadius.lg,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ],
    );
  }

  /// The running status or the error, in the room of the two lines it replaces.
  Widget _status(
    BuildContext context,
    DownloadProgress? progress,
    String? error,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DefaultTextStyle.merge(
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(
        color: progress == null ? scheme.error : scheme.onSurfaceVariant,
      ),
      child: progress != null
          ? DownloadStatusText(progress)
          : Semantics(liveRegion: true, child: Text(error!)),
    );
  }

  Widget _actionButton(AppLocalizations l10n, bool failed) {
    final name = widget.item.name;
    final progress = widget.progress;
    if (progress != null) {
      return downloadRunningButton(
        l10n,
        progress,
        name: name,
        onCancel: widget.onCancel,
      );
    }
    return switch (widget.item.state) {
      SkinStoreItemState.updateAvailable => KDownloadButton(
        icon: failed ? KIcons.refresh : KIcons.upload,
        tooltip: failed
            ? l10n.downloadRetry(name)
            : l10n.skinsCardUpdateTooltip(name),
        onPressed: widget.onAction,
      ),
      SkinStoreItemState.installed => KDownloadButton(
        icon: KIcons.delete,
        emphasis: KIconEmphasis.critical,
        tooltip: l10n.skinsCardRemoveTooltip(name),
        onPressed: widget.onAction,
      ),
      SkinStoreItemState.notInstalled ||
      SkinStoreItemState.needsNewerApp => KDownloadButton(
        icon: KIcons.download,
        tooltip: l10n.skinsCardInstallTooltip(name),
        onPressed: widget.onAction,
      ),
    };
  }
}

class _SkinStorePreviewPicture extends ConsumerWidget {
  const _SkinStorePreviewPicture({required this.item, required this.part});

  final SkinStoreItem item;
  final String part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final installed = item.installed;
    final preview = skinPartScreen(part).catalogPreview(item);
    final catalogUrl = dark
        ? (preview?.dark ?? preview?.light)
        : (preview?.light ?? preview?.dark);

    Uint8List? bytes;
    var loading = false;

    if (installed != null && installed.packageDir != null) {
      final local = ref.watch(
        skinInstalledPreviewProvider((
          installId: item.installId,
          dark: dark,
          part: part,
        )),
      );
      if (local.isLoading) {
        loading = true;
      } else {
        bytes = local.value;
      }
    }

    if (bytes == null &&
        !loading &&
        catalogUrl != null &&
        item.sourceRepoId != null) {
      final remote = ref.watch(
        skinCatalogPreviewProvider((
          repoId: item.sourceRepoId!,
          url: catalogUrl,
          sha256: item.catalogEntry?.sha256,
          size: item.catalogEntry?.size ?? item.size,
        )),
      );
      if (remote.isLoading) {
        loading = true;
      } else {
        bytes = remote.value;
      }
    }

    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: KRadius.md,
        ),
        child: ClipRRect(
          borderRadius: KRadius.md,
          child: loading
              ? const SizedBox.expand()
              : bytes == null
              ? _emptyTile(scheme)
              : KPreviewImage(
                  bytes: bytes,
                  intrinsicSize: _intrinsicSizeOf(bytes),
                  borderRadius: KRadius.md,
                  errorBuilder: (_, _, _) => _emptyTile(scheme),
                ),
        ),
      ),
    );
  }

  Size? _intrinsicSizeOf(Uint8List bytes) {
    final header = readImageHeader(
      bytes.length >= 4 &&
              bytes[0] == 0x52 &&
              bytes[1] == 0x49 &&
              bytes[2] == 0x46 &&
              bytes[3] == 0x46
          ? 'preview.webp'
          : 'preview.png',
      bytes,
    );
    if (header.problem != null || header.width <= 0 || header.height <= 0) {
      return null;
    }
    return Size(header.width.toDouble(), header.height.toDouble());
  }

  Widget _emptyTile(ColorScheme scheme) => Center(
    child: Icon(
      KIcons.imageOff,
      size: KIconSize.md,
      color: scheme.onSurfaceVariant,
    ),
  );
}

/// Skeleton placeholder card shown while the skin store is loading.
class SkinStorePlaceholderCard extends StatelessWidget {
  const SkinStorePlaceholderCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: scheme.surfaceContainerLow,
          shape: KShape.of(KRadius.lg),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x2,
            KSpace.x2,
            KSpace.x2,
            KSpace.x3,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1 / skinPreviewTileAspect,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: KRadius.md,
                  ),
                ),
              ),
              const KGap(KSpace.x3),
              KSkeletonLine(
                fontSize:
                    text.titleSmall?.fontSize ?? _placeholderTitleFontSize,
                widthFactor: 0.65,
              ),
              const KGap(KSpace.x2),
              KSkeletonLine(
                fontSize: text.bodySmall?.fontSize ?? _placeholderBodyFontSize,
                widthFactor: 0.4,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
