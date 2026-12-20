import 'package:material_ui/material_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_lines.dart';
import '../../../domain/playlists/playlist_models.dart';
import '../../menus/menu_model.dart';
import '../../menus/open_menu.dart';

/// The group a song's menu gets inside a playlist (normal mode): a single
/// "Move" row with ↑ / ↓ trailing buttons (only when the rows are in playlist
/// order with no filter, [canStep]; each button disabled at its end) and the
/// removal. In Favorites the removal is "Remove from Favorites" and the page
/// drops the heart row.
///
/// [onStep] and [onRemove] run when the row or button is chosen and look the
/// entry up again by its uid, so a menu opened before another change acts on
/// the right row, or on nothing when it is gone.
List<MenuItemSpec> playlistEntryMenuGroup(
  AppLocalizations l10n, {
  required bool isFavorites,
  required bool canStep,
  required bool isFirst,
  required bool isLast,
  required void Function(int delta) onStep,
  required Future<void> Function(BuildContext context) onRemove,
}) => [
  if (canStep)
    MenuItemSpec(
      MenuItemId.playlistMove,
      icon: KIcons.dragHandle,
      title: l10n.playlistMenuMove,
      enabled: !isFirst || !isLast,
      trailingActions: [
        MenuTrailingSpec(
          icon: KIcons.arrowUp,
          tooltip: l10n.playlistMenuMoveUp,
          enabled: !isFirst,
          action: MenuAction.run((_) async => onStep(-1)),
        ),
        MenuTrailingSpec(
          icon: KIcons.arrowDown,
          tooltip: l10n.playlistMenuMoveDown,
          enabled: !isLast,
          action: MenuAction.run((_) async => onStep(1)),
        ),
      ],
    ),
  MenuItemSpec(
    MenuItemId.playlistRemove,
    icon: isFavorites ? KIcons.heartOff : KIcons.playlistRemove,
    title: isFavorites
        ? l10n.playlistMenuRemoveFavorite
        : l10n.playlistMenuRemoveEntry,
    action: MenuAction.run(onRemove),
  ),
];

/// The menu of a missing row: its head (title, artist, "Not in library") and
/// the removal, nothing else (there is no song to act on).
Future<void> openMissingEntryMenu(
  BuildContext context, {
  required PlaylistEntryView entry,
  required bool isFavorites,
  required Future<void> Function(BuildContext context) onRemove,
  bool viaKeyboard = false,
}) => openMenu(context, (container, env) async {
  final l10n = env.l10n;
  final info = entry.info;
  return MenuSpec(
    header: MenuHeader(
      image: MenuImage.track,
      title: info.title,
      subtitle: trackArtistLine(info),
      note: l10n.playlistNotInLibrary,
      fixedThreeLines: true,
      // Not in the library: the placeholder, no cover.
      art: TrackArt.local(coverKey: null, seed: info.coverSeed),
    ),
    groups: [
      playlistEntryMenuGroup(
        l10n,
        isFavorites: isFavorites,
        canStep: false,
        isFirst: true,
        isLast: true,
        onStep: (_) {},
        onRemove: onRemove,
      ),
    ],
  );
}, viaKeyboard: viaKeyboard);
