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
  final double height;
  final double iconSize;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final asyncBytes = ref.watch(
      skinPreviewBytesProvider((style: skin, dark: dark)),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: asyncBytes.when(
          loading: () => const SizedBox.expand(),
          error: (_, _) => _emptyTile(context),
          data: (bytes) {
            if (bytes == null) return _emptyTile(context);
            return ClipRRect(
              borderRadius: borderRadius,
              // reuse-ok: plugin-image: rectangular 5:2 skin preview (PNG or WebP), not a square plugin icon
              child: Image.memory(
                bytes,
                width: double.infinity,
                height: height,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => _emptyTile(context),
              ),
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
