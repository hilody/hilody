import 'package:flutter/foundation.dart' show ValueListenable, VoidCallback;
import 'package:flutter/widgets.dart' show BuildContext, IconData, Widget;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/menu_targets.dart';
import 'ask_ai_entry.dart';
import 'menu_actions.dart';
import 'menu_origin.dart';

export 'menu_actions.dart';

/// Key of the "Nâng cao" sub-page in [MenuSpec.pages].
const String advancedPageKey = 'advanced';

/// Key of the "Đi tới" sub-page in [MenuSpec.pages].
const String goToPageKey = 'goTo';

/// Key of the "Sao chép" sub-page in [MenuSpec.pages].
const String copyPageKey = 'copy';

/// Stable name of a menu row, so tests and callers do not match on text.
enum MenuItemId {
  goTo,
  copy,
  goAlbum,
  goArtist,
  goAlbumArtist,
  goGenre,
  goLanguage,
  goFolder,
  reveal,
  play,
  shuffle,
  playDirect,
  playlist,
  favorite,
  library,
  edit,
  select,
  ai,
  advanced,
  lyrics,
  showLyrics,
  hide,
  delete,
  split,
  languageSettings,
  copyPath,
  exclude,
  link,
  copyLink,
  openOnSource,
  playlistMove,
  playlistRemove,
  playlistEdit,
  playlistDelete,
  playlistDuplicate,
  playlistRemoveDuplicates,
  playlistRemoveMissing,
  playlistFavoriteAll,
  playlistSaveAs,
  playlistClearFavorites,
  playlistExportM3u,
  playlistExportM3uRelative,
  playlistAskAi,
  queueAppend,
  sleepTimer,
  translate,
  visualEffects,
  playThis,
  playNext,
  removeFromQueue,
  radio,
}

/// A chip under a row: one of several targets.
class MenuChipSpec {
  const MenuChipSpec(this.label, this.action);
  final String label;
  final MenuAction action;
}

/// The icon button at the end of a row.
class MenuTrailingSpec {
  const MenuTrailingSpec({
    required this.icon,
    required this.tooltip,
    required this.action,
    this.enabled = true,
  });
  final IconData icon;
  final String tooltip;
  final MenuAction action;
  final bool enabled;
}

/// The cover of an album, shown in place of a row's icon.
class MenuCover {
  const MenuCover(this.itemKey, this.coverKey);

  /// Encoded `AlbumKey` (where a custom cover is stored).
  final String itemKey;
  final String? coverKey;

  @override
  bool operator ==(Object other) =>
      other is MenuCover &&
      other.itemKey == itemKey &&
      other.coverKey == coverKey;

  @override
  int get hashCode => Object.hash(itemKey, coverKey);
}

/// One row of a menu page.
///
/// At most one of [action], [page] and [chips] drives it. [soon] dims the row
/// with the "coming soon" label; `enabled: false` dims it without one (a
/// "no album" row). [pro] marks the Pro surface.
class MenuItemSpec {
  const MenuItemSpec(
    this.id, {
    this.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
    this.page,
    this.chips = const [],
    this.chipsOpen = false,
    this.trailing,
    this.trailingActions = const [],
    this.enabled = true,
    this.soon = false,
    this.danger = false,
    this.pro = false,
    this.selected,
    this.cover,
    this.hint,
    this.shortcut,
    this.liveTitle,
    this.liveSubtitle,
    this.loading = false,
    this.liveLoading,
  });

  final MenuItemId id;

  /// Optional stable row key for [KMenuRow.key] when two rows in a page may
  /// share a title and sub-page.
  final Object? key;
  final IconData icon;
  final String title;
  final String? subtitle;
  final MenuAction? action;

  /// Key of the sub-page in [MenuSpec.pages] this row opens.
  final String? page;
  final List<MenuChipSpec> chips;
  final bool chipsOpen;
  final MenuTrailingSpec? trailing;
  final List<MenuTrailingSpec> trailingActions;
  final bool enabled;
  final bool soon;
  final bool danger;
  final bool pro;

  /// Explicit selection state for a custom [MenuItemId.select] replacement so
  /// callers never infer selection state from an icon.
  final bool? selected;

  /// Album cover drawn in place of [icon].
  final MenuCover? cover;

  /// Explanation of the row (ui-hints): the row's accessible description,
  /// never shown as the subtitle.
  final String? hint;

  /// Key hint shown at the row's end (desktop only: the caller sets it
  /// there), e.g. "Delete".
  final String? shortcut;

  /// Title / subtitle that change while the menu is open (a ticking timer);
  /// each shows instead of [title] / [subtitle] (keep those as the label at
  /// build time).
  final ValueListenable<String>? liveTitle;
  final ValueListenable<String>? liveSubtitle;

  /// Draws a single-line skeleton placeholder in place of the title while data
  /// is still being fetched (inert while loading).
  final bool loading;

  /// Live loading flag overriding [loading] while the menu is open.
  final ValueListenable<bool>? liveLoading;

  /// Whether the row does anything when chosen.
  bool get active => enabled && !soon;
}

/// A sub-page of a menu: a title, an optional note, groups of rows (a group
/// may carry a heading).
class MenuPageSpec {
  const MenuPageSpec({
    required this.title,
    required this.groups,
    this.note,
    this.groupTitles = const [],
  });

  final String title;
  final String? note;
  final List<List<MenuItemSpec>> groups;

  /// Heading of each group by index; missing or null = none.
  final List<String?> groupTitles;
}

/// The picture at the top of a menu.
enum MenuImage { track, album, artist, tile, folder, playlist }

class MenuHeader {
  const MenuHeader({
    required this.image,
    required this.title,
    this.subtitle,
    this.itemKey = '',
    this.art,
    this.leadingBuilder,
    this.tileIcon,
    this.autoCovers = const [],
    this.note,
    this.noteDanger = false,
    this.fixedThreeLines = false,
    this.action,
  });

  final MenuImage image;
  final String title;
  final String? subtitle;

  /// Encoded key of the album or artist (where its custom cover is stored).
  final String itemKey;

  /// The picture: a track's or plugin item's art, the local cover of an album
  /// or artist, or the seed of a tile's colours; null = none.
  final TrackArt? art;

  /// Optional custom leading picture (e.g. a remote cloud browse cover when no
  /// local cover key exists yet). Wins over [art] when provided.
  final Widget Function(BuildContext context, double side)? leadingBuilder;

  /// Icon of a [MenuImage.tile].
  final IconData? tileIcon;

  /// Pictures of the first tracks of a playlist ([MenuImage.playlist]): the
  /// automatic cover when it has no custom one.
  final List<TrackArt> autoCovers;

  /// Third line under the subtitle, one line with an ellipsis (e.g. a song's
  /// duration / source or a playlist's description); null = none.
  final String? note;

  /// Colours [note] with `colorScheme.error` (e.g. removed plugin line on a
  /// song menu header), without strikethrough.
  final bool noteDanger;

  /// True for song headers: always reserves exactly 3 single-line slots
  /// (title / subtitle / note), each ellipsized, even when a line is empty.
  final bool fixedThreeLines;

  /// Icon button at the header's end, centred on the image; null = none.
  final MenuTrailingSpec? action;
}

/// Whether a menu's sticky action bar uses the 5 song slots or 4 collection
/// slots.
enum MenuBarKind { song, collection }

/// Sticky bottom action bar (`KMenuActionBar`) for a menu.
///
/// Song bars hold 5 fixed slots (Next · Queue · Favorite · Playlist · Select).
/// Collection bars hold 4 fixed slots (Next · Queue · Like all · Playlist).
/// Unavailable slots keep their position and show [disabledReason] in tooltip
/// and semantics.
class MenuActionBarSpec {
  const MenuActionBarSpec({
    required this.kind,
    this.queueIds = const [],
    this.playNext,
    this.enqueue,
    this.favoriteIds = const [],
    this.favoriteOn = false,
    this.favoriteLive,
    this.favoriteAction,
    this.favoriteToggle,
    this.favoriteClosesWhenOn = false,
    this.favoriteClosesWhenOff = false,
    this.favoriteDisabledReason,
    this.playlistAction,
    this.playlistDisabledReason,
    this.selectAction,
    this.selected = false,
    this.selectDisabledReason,
  });

  final MenuBarKind kind;
  final List<TrackId> queueIds;

  /// Custom "Play next" handler (e.g. online/cloud browse cards that upsert on
  /// press); null runs `MenuActionRunner.playNext(queueIds)`.
  final VoidCallback? playNext;

  /// Custom "Add to end of queue" handler; null runs
  /// `MenuActionRunner.enqueue(queueIds)`.
  final VoidCallback? enqueue;

  /// Tracks watched for the live favorite state when [favoriteLive] is null.
  final List<TrackId> favoriteIds;

  /// Initial favorite state when built (used if rendered statically without a
  /// live notifier).
  final bool favoriteOn;

  /// Caller-owned live favorite notifier (used by browse menus whose favorite
  /// state comes from a locator provider instead of [TrackId]).
  final ValueListenable<bool>? favoriteLive;

  /// Static fallback action when no live notifier is attached.
  final MenuAction? favoriteAction;

  /// Builds the toggle action given the current `on` value (`true` = currently
  /// favorited, so action removes it; `false` = adds it). When null, falls back
  /// to `MenuAction.favorite(favoriteIds, on: !currentOn)`.
  final MenuAction Function(bool currentOn)? favoriteToggle;

  /// True when turning favorites OFF must close the menu first (e.g. online
  /// songs or mixed collections that open the unfavorite confirmation dialog).
  final bool favoriteClosesWhenOn;

  /// True when turning favorites ON must close the menu first (e.g. online
  /// songs outside the library where adding ♥ also adds them to the library,
  /// which would leave "Add to library" stale).
  final bool favoriteClosesWhenOff;

  /// Non-null keeps the favorite slot in place, dimmed, with this reason.
  final String? favoriteDisabledReason;

  final MenuAction? playlistAction;
  final String? playlistDisabledReason;

  final MenuAction? selectAction;
  final bool selected;
  final String? selectDisabledReason;

  MenuActionBarSpec copyWith({
    MenuAction? selectAction,
    bool? selected,
    String? selectDisabledReason,
    bool clearSelectDisabled = false,
    String? favoriteDisabledReason,
    bool clearFavoriteDisabled = false,
    bool? favoriteClosesWhenOn,
    bool? favoriteClosesWhenOff,
  }) => MenuActionBarSpec(
    kind: kind,
    queueIds: queueIds,
    playNext: playNext,
    enqueue: enqueue,
    favoriteIds: favoriteIds,
    favoriteOn: favoriteOn,
    favoriteLive: favoriteLive,
    favoriteAction: favoriteAction,
    favoriteToggle: favoriteToggle,
    favoriteClosesWhenOn: favoriteClosesWhenOn ?? this.favoriteClosesWhenOn,
    favoriteClosesWhenOff: favoriteClosesWhenOff ?? this.favoriteClosesWhenOff,
    favoriteDisabledReason: clearFavoriteDisabled
        ? null
        : favoriteDisabledReason ?? this.favoriteDisabledReason,
    playlistAction: playlistAction,
    playlistDisabledReason: playlistDisabledReason,
    selectAction: selectAction ?? this.selectAction,
    selected: selected ?? this.selected,
    selectDisabledReason: clearSelectDisabled
        ? null
        : selectDisabledReason ?? this.selectDisabledReason,
  );
}

/// A whole menu, built before it is shown.
class MenuSpec {
  const MenuSpec({
    required this.header,
    required this.groups,
    this.advanced = const [],
    this.pages = const {},
    this.queueIds = const [],
    this.actionBar,
    this.origin,
    this.favoriteClosesMenu = false,
    this.favoriteClosesWhenOff = false,
  });

  final MenuHeader header;
  final List<List<MenuItemSpec>> groups;

  /// Groups of the "Nâng cao" sub-page; the builder adds the row that opens
  /// it to [groups] when this is not empty.
  final List<List<MenuItemSpec>> advanced;
  final Map<String, MenuPageSpec> pages;

  /// The tracks "Play next" and "Add to queue" take, captured when the menu
  /// was built (the list may change before a button is pressed). Empty = no
  /// queue footer.
  final List<TrackId> queueIds;

  /// Fixed sticky action bar at the bottom of the menu; mutually exclusive with
  /// the legacy 2-button footer (rendered whenever non-null).
  final MenuActionBarSpec? actionBar;

  /// The page the menu was opened from, kept for rows that depend on it
  /// (a song's "Add to playlist" leaves out the playlist it is listed in).
  final MenuOrigin? origin;

  /// True when un-favoriting an online song must close the menu first to show
  /// the confirmation dialog.
  final bool favoriteClosesMenu;

  /// True when favoriting an online song outside the library must close the
  /// menu first because the DB trigger also adds it to the library.
  final bool favoriteClosesWhenOff;

  /// A copy with selected fields replaced; every other field is kept.
  MenuSpec copyWith({
    List<List<MenuItemSpec>>? groups,
    List<List<MenuItemSpec>>? advanced,
    Map<String, MenuPageSpec>? pages,
    List<TrackId>? queueIds,
    MenuActionBarSpec? actionBar,
    bool clearActionBar = false,
  }) => MenuSpec(
    header: header,
    groups: groups ?? this.groups,
    advanced: advanced ?? this.advanced,
    pages: pages ?? this.pages,
    queueIds: queueIds ?? this.queueIds,
    actionBar: clearActionBar ? null : actionBar ?? this.actionBar,
    origin: origin,
    favoriteClosesMenu: favoriteClosesMenu,
    favoriteClosesWhenOff: favoriteClosesWhenOff,
  );
}

/// What a builder needs besides its data.
class MenuEnv {
  const MenuEnv({
    required this.l10n,
    required this.canReveal,
    required this.pathOf,
    this.trash = false,
    this.askAi,
  });

  final AppLocalizations l10n;

  /// The file manager can show a file (Linux); false dims the rows.
  final bool canReveal;

  /// Absolute path of a folder of the library; null when unknown.
  final String? Function(FolderRef folder) pathOf;

  /// Desktop: deleting moves the files to the Trash.
  final bool trash;

  /// The "Ask AI" entry; null while the app has none (the rows are "coming
  /// soon").
  final AskAiEntry? askAi;
}
