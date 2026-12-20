import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/cover_files.dart';
import '../../../media/domain/remote_covers.dart';
import '../../../media/domain/track_art.dart';
import '../../../playback/ui/track_cover.dart';
import '../browse/item_covers.dart';
import '../playlist_common/playlist_cover.dart';
import 'menu_model.dart';

/// The top of a menu: picture, name and a line under it. The picture is 56
/// on the mobile shell and 64 on desktop.
class MenuHeaderView extends StatelessWidget {
  const MenuHeaderView({
    super.key,
    required this.header,
    this.onAction,
    this.onActionOver,
  });

  final MenuHeader header;

  /// Runs the header's [MenuHeader.action] (the renderer owns the runner).
  final VoidCallback? onAction;

  /// Runs a [RunOverAction] header action with the menu still open; true
  /// closes the menu afterwards. Null falls back to [onAction].
  final Future<bool> Function()? onActionOver;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final side = FormFactor.of(context) == FormFactor.mobile ? 56.0 : 64.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.x1),
      child: Row(
        children: [
          _image(context, side),
          const KGap(KSpace.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  header.title,
                  maxLines: header.fixedThreeLines ? 1 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (header.fixedThreeLines) ...[
                  _fixedLine(
                    header.subtitle ?? '',
                    textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  _fixedLine(
                    header.note ?? '',
                    textTheme.bodySmall?.copyWith(
                      color: header.noteDanger
                          ? scheme.error
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ] else ...[
                  if (header.subtitle != null && header.subtitle!.isNotEmpty)
                    Text(
                      header.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  if (header.note != null && header.note!.isNotEmpty)
                    Text(
                      header.note!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: header.noteDanger
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (header.action != null)
            KIconButton(
              icon: header.action!.icon,
              tooltip: header.action!.tooltip,
              onPressed: _pressed(context),
            ),
        ],
      ),
    );
  }

  /// One reserved single-line slot for 3-line song headers; empty text still
  /// occupies one line height and is excluded from semantics.
  Widget _fixedLine(String text, TextStyle? style) {
    final widget = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      softWrap: false,
      style: style,
    );
    return text.isEmpty ? ExcludeSemantics(child: widget) : widget;
  }

  /// A [RunOverAction] runs over the open menu (the menu closes only when it
  /// reports done); any other action closes the menu first, like a row.
  VoidCallback? _pressed(BuildContext context) {
    if (header.action?.action is RunOverAction && onActionOver != null) {
      return () => unawaited(_runOver(context));
    }
    if (onAction == null) return null;
    return () {
      Navigator.of(context).pop();
      onAction!();
    };
  }

  Future<void> _runOver(BuildContext context) async {
    final route = ModalRoute.of(context);
    final done = await onActionOver!();
    // Only this menu's own route: a menu already closing must not pop the
    // page under it.
    if (done && context.mounted && (route?.isCurrent ?? false)) {
      Navigator.of(context).pop();
    }
  }

  Widget _image(BuildContext context, double side) {
    final custom = header.leadingBuilder;
    if (custom != null) {
      return ExcludeSemantics(child: custom(context, side));
    }
    final radius = BorderRadius.circular(12);
    final art = header.art;
    // A plugin item (a song, album, artist or playlist card) has no library
    // row: its picture is drawn by the one track-picture widget.
    if (art != null && art.remote != null && art.coverKey == null) {
      return ExcludeSemantics(
        child: TrackCover(
          art: art,
          size: CoverSize.thumb,
          dimension: side,
          radius: radius,
          circle:
              header.image == MenuImage.artist ||
              art.remote?.kind == RemoteCoverKind.artist,
        ),
      );
    }
    switch (header.image) {
      case MenuImage.track:
        return ExcludeSemantics(
          child: TrackCover(
            art: art ?? TrackArt.none,
            size: CoverSize.thumb,
            dimension: side,
            radius: radius,
          ),
        );
      case MenuImage.album:
        return AlbumCover(
          itemKey: header.itemKey,
          coverKey: art?.coverKey,
          dimension: side,
          radius: radius,
        );
      case MenuImage.artist:
        return ArtistCover(
          itemKey: header.itemKey,
          name: header.title,
          coverKey: art?.coverKey,
          dimension: side,
        );
      case MenuImage.tile:
        if (art == null) {
          final scheme = Theme.of(context).colorScheme;
          return _IconTile(
            side: side,
            fill: scheme.secondaryContainer,
            ink: scheme.onSecondaryContainer,
            icon: header.tileIcon ?? KIcons.songs,
          );
        }
        final colors = KCoverPlaceholderColors.of(
          art.seed,
          Theme.of(context).brightness,
        );
        return _IconTile(
          side: side,
          fill: colors.fill,
          ink: colors.ink,
          icon: header.tileIcon ?? KIcons.songs,
        );
      case MenuImage.playlist:
        return PlaylistCover(
          uid: header.itemKey,
          autoCovers: header.autoCovers,
          dimension: side,
          radius: radius,
        );
      case MenuImage.folder:
        final scheme = Theme.of(context).colorScheme;
        return _IconTile(
          side: side,
          fill: scheme.secondaryContainer,
          ink: scheme.onSecondaryContainer,
          icon: KIcons.folders,
        );
    }
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({
    required this.side,
    required this.fill,
    required this.ink,
    required this.icon,
  });

  final double side;
  final Color fill;
  final Color ink;
  final IconData icon;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: SizedBox.square(
        dimension: side,
        child: Icon(icon, color: ink, size: side * 0.5),
      ),
    ),
  );
}
