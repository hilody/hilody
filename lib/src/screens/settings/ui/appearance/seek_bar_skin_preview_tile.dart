import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/domain/skin_seek_style.dart';
import '../../../../playback/state/seek_skin_providers.dart';
import 'seek_bar_previews.dart' show seekPreviewHeight;

/// Static preview picture of an installed seek bar skin (`preview.seekbar` for
/// the current theme brightness), read through [InstalledSkinSeekStyle.readAsset].
///
/// Missing, oversized or corrupt images render an empty tile with an icon while
/// leaving the surrounding card or picker row usable.
class SkinSeekPreviewTile extends ConsumerWidget {
  const SkinSeekPreviewTile({
    super.key,
    required this.skin,
    this.height = seekPreviewHeight,
    this.iconSize = KIconSize.md,
    this.borderRadius = KRadius.sm,
  });

  final InstalledSkinSeekStyle skin;

  /// Null fills the box the tile is given (a 5:2 card).
  final double? height;
  final double iconSize;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final asyncPreview = ref.watch(
      skinPreviewImageProvider((style: skin, dark: dark)),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: double.infinity,
        height: height ?? double.infinity,
        child: asyncPreview.when(
          loading: () => const SizedBox.expand(),
          error: (_, _) => _emptyTile(context),
          data: (preview) {
            if (preview == null) return _emptyTile(context);
            return KPreviewImage(
              bytes: preview.bytes,
              intrinsicSize: preview.intrinsicSize,
              height: height,
              borderRadius: borderRadius,
              errorBuilder: (_, _, _) => _emptyTile(context),
            );
          },
        ),
      ),
    );
  }

  Widget _emptyTile(BuildContext context) => Center(
    child: Icon(
      KIcons.imageOff,
      size: iconSize,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}
