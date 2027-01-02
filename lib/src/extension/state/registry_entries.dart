import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderContainer, WidgetRef;
import 'package:hilody_source_api/hilody_source_api.dart'
    show CloudSource, SourceError;

import '../domain/license.dart';

/// Entry of the navigation (sidebar on desktop and mobile, plus the bottom bar
/// on mobile below 600 dp wide).
///
/// From 600 dp wide the mobile shell has no bar, so an item with
/// `mobileTab: true` and `sidebar: false` is reachable only through its
/// listed children, if it has any.
class NavItem {
  const NavItem({
    required this.id,
    required this.path,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.order,
    this.mobileTab = true,
    this.footer = false,
    this.pushed = false,
    this.parentId,
    this.sidebar = true,
    int? mobileOrder,
    this.comingSoon = false,
    this.onSelect,
    this.isRootPath,
    this.childPrefix,
  }) : mobileOrder = mobileOrder ?? order;

  final String id;

  /// Absolute location of the item's root page; the registry must hold a
  /// route with exactly this path.
  final String path;
  final IconData icon;
  final IconData selectedIcon;
  final String Function(BuildContext context) label;

  /// Ascending; ties keep registration order.
  final int order;

  /// Shown as a button of the mobile bottom bar. The others are reached from a
  /// page (a link, the header's Search button) and are never highlighted there.
  final bool mobileTab;

  /// Sidebars: listed after the theme control and the sleep timer row, at the
  /// end of the scrolling list, instead of among the main items.
  /// Mobile: with [mobileTab] it is a bottom-bar button that is highlighted only
  /// at its root page and always opens that page, like Settings.
  final bool footer;

  /// Opens above the shell as a full page with its own back (the sidebar still
  /// lists it) instead of being a tab of the shell.
  final bool pushed;

  /// Id of the tab item whose branch hosts this item's route (a child route of
  /// the parent's path). Not a branch, not in the mobile bar; the desktop
  /// sidebar lists it and marks it selected while the location is at or under
  /// [path].
  final String? parentId;

  /// Listed in the sidebar of both shells. False for Search and, once the six library
  /// lists exist, for the Library tab.
  final bool sidebar;

  /// Position in the mobile bottom bar (ascending); defaults to [order].
  final int mobileOrder;

  /// Shown dimmed with a "coming soon" tooltip, not selectable; needs no route.
  final bool comingSoon;

  /// Runs instead of navigating to [path] (for example Queue opens the Now
  /// Playing queue tab). An item with [onSelect] needs no route at [path].
  final void Function(BuildContext context)? onSelect;

  /// Extra root pages of the tab, for a tab whose [path] only redirects to a
  /// child list page (Library: `/library` -> `/library/songs`). Null means
  /// the root is [path] itself.
  ///
  /// A tab whose [path] only redirects to a child page must set this, covering
  /// every page the redirect can land on. Otherwise mobile Back inside that
  /// tab goes to the tab path, which redirects back, and Back does nothing.
  final bool Function(String path)? isRootPath;

  /// Location prefix of pages that belong to this tab although they are not
  /// below [path]: Home is `/`, so a page under `/` would otherwise match
  /// every tab; its see-all pages live at `/home/...` and set this to
  /// `/home`. Null for every other tab.
  final String? childPrefix;

  /// Whether [path] (a location path, no query) is a root page of this tab:
  /// the place where Back leaves the tab instead of going to a previous page.
  bool atRoot(String path) =>
      path == this.path || (isRootPath?.call(path) ?? false);

  /// Whether this item is a shell tab with its own branch: not pushed, not a
  /// child of another item, and one that navigates.
  bool get isBranch =>
      !pushed && parentId == null && !comingSoon && onSelect == null;

  /// Whether [location] is this item's page or below it.
  bool containsLocation(String location) =>
      location == path ||
      (path != '/' &&
          location.startsWith(path.endsWith('/') ? path : '$path/')) ||
      (childPrefix != null &&
          (location == childPrefix || location.startsWith('$childPrefix/')));
}

/// Where the root page of Settings draws a [SettingsSection].
enum SettingsSlot {
  /// A block of its own, after the blocks of the app.
  end,

  /// A row of the last block, above About. When any section uses this slot,
  /// the app leaves out its own Hilody Pro row.
  edition,

  /// A row where the Integrations row is. When any section uses this slot, the
  /// app leaves out its own row.
  integrations,
}

/// Block or row on the Settings page. A section of a slot other than
/// [SettingsSlot.end] builds exactly one row.
class SettingsSection {
  const SettingsSection({
    required this.id,
    required this.order,
    required this.builder,
    this.slot = SettingsSlot.end,
  });

  final SettingsSlot slot;

  final String id;
  final int order;
  final WidgetBuilder builder;
}

/// Content an extension shows in the shell's shared right panel (desktop),
/// beside the built-in queue. The shell looks surfaces up by [id]; `'chat'` is
/// the AI chat (Pro). One surface per id.
class PanelSurface {
  const PanelSurface({
    required this.id,
    required this.order,
    required this.body,
    this.menu,
  });

  /// Stable id the shell asks for, e.g. `'chat'`.
  final String id;
  final int order;

  /// Fills the panel under its header.
  final WidgetBuilder body;

  /// The header's ⋮ menu; null shows no button.
  final WidgetBuilder? menu;
}

/// A block the song info page draws right after its Tags group (the saved
/// lyrics of the song, say). One section per id; sections run by ascending
/// [order].
class SongDetailSection {
  const SongDetailSection({
    required this.id,
    required this.order,
    required this.build,
  });

  /// Stable id, unique across extensions.
  final String id;
  final int order;

  /// Draws the section for the track with id [trackId] (a plain int: this
  /// module only knows `foundation`). It should draw nothing, not fail, when
  /// it has nothing to show.
  final Widget Function(BuildContext context, int trackId) build;
}

/// The UI of the local copies. A null function draws nothing at its place.
class LocalCopiesUi {
  const LocalCopiesUi({
    this.menuRows,
    this.rowMark,
    this.headerLine,
    this.removalNote,
    this.libraryPage,
    this.homeShelf,
    this.settingsBlock,
    this.available,
  });

  /// Menu rows for [target], worded in [locale]; empty = no row.
  final Future<List<KeepRow>> Function(KeepTarget target, Locale locale)?
  menuRows;

  /// The state mark on the row of track [trackId]. Always returns a widget:
  /// it listens to the extension's own state and draws at zero size when it
  /// has nothing to show. Inside the widget, `KMediaRowHighlight.of` says
  /// whether the row is highlighted.
  final Widget Function(BuildContext context, int trackId)? rowMark;

  /// The line under the title of a playlist or an album. Same rule as [rowMark].
  final Widget Function(BuildContext context, KeepTarget target)? headerLine;

  /// The line in the dialog that removes the account [sourceUid]. Same rule
  /// as [rowMark].
  final Widget Function(BuildContext context, String sourceUid)? removalNote;

  /// The body of the Offline tab of the Library; the app draws the page header
  /// and the tab row above it.
  final WidgetBuilder? libraryPage;

  /// The shelf of Home, right after Recently played. It and [settingsBlock]
  /// sit in a scrolling column, so both need a finite height.
  final WidgetBuilder? homeShelf;

  /// The block of Settings › Library, under the cloud block.
  final WidgetBuilder? settingsBlock;

  /// Whether there is anything to show at the three places above. Read at any
  /// time, so it must never wait or throw; null or false draws none of them.
  /// It must not change while widgets are being built.
  final ValueListenable<bool>? available;
}

/// What the user points at. The app builds it; the extension only reads it.
class KeepTarget {
  const KeepTarget({
    required this.trackIds,
    this.kind,
    this.key,
    this.title,
    this.installId,
    this.loadIds,
  });

  /// With [loadIds] only the ones that already have a row: none for an album,
  /// a playlist or a folder.
  final List<int> trackIds;

  /// `'playlist'` or `'album'`; null = one or several loose tracks. With
  /// [loadIds] these are the server's own, and `'folder'` is one more.
  final String? kind;

  /// `playlists.uid` is stable. An album key changes when tags are edited or
  /// the album grouping changes: it is only a hint, an album is recognised by
  /// [trackIds]. With [loadIds] it is stable: the account's uid, a colon and
  /// the server's id of the item.
  final String? key;
  final String? title;

  /// The install of the plugin the songs are from, for an extension to decide
  /// before it adds a row; null for any other source.
  final String? installId;

  /// Set for something browsed on a server: reads its songs, makes the rows
  /// they lack and gives all their ids. To be called only once the user chose
  /// to keep it. It goes on when the user leaves the page. Null when that
  /// failed, which the app has then said, or when the user cancelled it.
  final Future<List<int>?> Function()? loadIds;
}

/// One menu row an extension adds for a [KeepTarget].
class KeepRow {
  const KeepRow({
    required this.icon,
    required this.title,
    this.locked = false,
    required this.run,
  });

  final IconData icon;
  final String title;

  /// Drawn dimmed with the Pro mark and not tappable.
  final bool locked;
  final Future<void> Function(BuildContext context) run;
}

/// Button in the right side of the desktop top bar and in the mobile page header
/// (outside Settings).
class TopBarAction {
  const TopBarAction({
    required this.id,
    required this.order,
    required this.builder,
  });

  final String id;
  final int order;
  final WidgetBuilder builder;
}

/// What a startup hook may use. Hooks run after the public database is open and
/// migrated, so an extension can migrate its own tables here. They run before
/// the provider scope exists, so everything they need is handed over here.
class StartupContext {
  const StartupContext({
    required this.connection,
    required this.dataDir,
    required this.cacheDir,
    required this.configDir,
    required this.deviceId,
  });

  /// The public database's connection, already open and migrated (from
  /// `AppDatabase.openedConnection()`); an extension opens its own drift
  /// database on it (`ProDatabase.connect(context.connection)`).
  final DatabaseConnection connection;

  /// The app's persistent data folder (`AppPaths.dataDir`), already created.
  final Directory dataDir;

  /// The app's re-creatable cache folder (`AppPaths.cacheDir`), already
  /// created.
  final Directory cacheDir;

  /// The app's settings folder (`AppPaths.configDir`), already created.
  final Directory configDir;

  /// The app's public install id: random, stable for this install, the same
  /// value as `deviceIdProvider`.
  final String deviceId;
}

/// Runs when the app goes to the background or asks to exit, after the settings
/// store is flushed. Use it to persist state that is otherwise written lazily.
typedef FlushHook = Future<void> Function(ProviderContainer container);

typedef StartupHook = Future<void> Function(StartupContext context);

/// Runs after the first frame, exactly once for each ProviderScope, in
/// registration order. A hook that throws is logged and does not stop the
/// hooks after it. That covers its synchronous part only: a hook that starts
/// async work handles the errors of that work itself.
typedef AppStartHook = void Function(ProviderContainer container);

/// Builds the add page ([uid] null) or the edit page of an account. [prefill]
/// is an `AccountPrefill` of the library module, which this module cannot name.
/// [setupPath] is set while the first run is open.
typedef CloudAccountPageBuilder = Widget Function(
  BuildContext context, {
  String? uid,
  Object? prefill,
  String? setupPath,
});

/// A row a cloud source puts between the songs of an open folder. The app gives
/// it a place and nothing else: the source draws it and pads it.
class FolderInsert {
  const FolderInsert({
    required this.beforeSong,
    required this.key,
    required this.builder,
  });

  /// The songs above it, in the order shown; 0 is above the first one. A
  /// position past the songs read so far waits for more pages and is dropped
  /// when the folder ends first. A negative one never shows.
  final int beforeSong;

  /// Keeps the row's state across rebuilds; unique within the folder.
  final Key key;

  /// Gets the list's width and is as high as its content. One that fills any
  /// height and holds a list or a `LayoutBuilder` gets 800 dp. A builder that
  /// throws leaves this row out; an error further down its tree does not. A row
  /// that watches something does it in a `Consumer` of its own.
  final WidgetBuilder builder;
}

/// What the app says when deleting an account of a source whose sign-in is a
/// session at a server.
class CloudSignOutTexts {
  const CloudSignOutTexts({
    required this.failed,
    this.done,
    this.lead,
    this.kept,
  });

  /// The first paragraph of the delete question. Null = none.
  final String Function(BuildContext context)? lead;

  /// The last line of the delete question: what stays at the server. Null =
  /// the common one.
  final String Function(BuildContext context)? kept;

  /// The sentence after "account deleted" when the session may still be alive:
  /// how the user ends it.
  final String Function(BuildContext context) failed;

  /// Replaces "account deleted" when the session has ended. Null = keep it.
  final String Function(BuildContext context, String name)? done;
}

/// What removing a folder of a source from the Library says. A null one keeps
/// the common text.
class CloudFolderRemoveTexts {
  const CloudFolderRemoveTexts({
    required this.hint,
    required this.detail,
    this.body,
    this.confirm,
  });

  /// Under the menu row: what stays at the server.
  final String hint;

  /// The second paragraph of the question: what stays at the server.
  final String detail;

  /// The first paragraph of the question: what leaves the Library.
  final String? body;

  /// The button that removes; a few words.
  final String? confirm;
}

/// A cloud source and how the app shows it.
class CloudSourceEntry {
  const CloudSourceEntry({
    required this.source,
    required this.name,
    required this.shortName,
    required this.icon,
    required this.hint,
    required this.emptyText,
    required this.accountPage,
    this.requiredFeature,
    this.folderInserts,
    this.sharesWithAi = true,
    this.signOut,
    this.lapsedText,
    this.lockedText,
    this.rescanTexts,
    this.about,
    this.folderRow,
    this.folderRemoveTexts,
    this.libraryEmptyText,
    this.needsLoginText,
    this.libraryAddRows,
    this.rootTop,
    this.rootEmpty,
    this.rootIsLibrary = false,
    this.folderEmptyText,
    this.folderErrorText,
    this.accountDetail,
    this.busyTexts,
    this.unreachableText,
  });

  final CloudSource source;
  final String Function(BuildContext context) name;
  final String Function(BuildContext context) shortName;
  final IconData icon;

  /// The line under the name where the user picks a source.
  final String Function(BuildContext context) hint;

  /// The text of the page while there is no account.
  final String Function(BuildContext context) emptyText;
  final CloudAccountPageBuilder accountPage;

  /// Null = free.
  final ProFeature? requiredFeature;

  /// The rows between the songs of the folder [folderId] (`''` is the root) of
  /// the account [uid]; only asked for a source of folders. It is called on
  /// every build of the folder page, so it must be cheap and start no work
  /// itself: it watches a provider through [ref], which builds the page again
  /// when the answer changes. Not asked while searching or while the source is
  /// locked. The rows are no songs: not played, counted or selected. Null =
  /// none.
  ///
  /// An answer of null = this folder never has such rows, so its songs keep
  /// their fixed extent and a jump far down stays cheap. An empty list = none
  /// yet. The answer for a folder must not change between the two.
  final List<FolderInsert>? Function(
    WidgetRef ref, {
    required String uid,
    required String folderId,
  })?
  folderInserts;

  /// False = nothing about this source's songs may reach the AI.
  final bool sharesWithAi;

  /// Null = deleting an account says nothing about signing out. With it, the
  /// delete question stays open while the server is asked.
  final CloudSignOutTexts? signOut;

  /// The whole text under the title of the locked page when Pro could not be
  /// checked again in time and an account is kept: how to go on without a new
  /// sign-in. Null = the common one.
  final String Function(BuildContext context)? lapsedText;

  /// The whole text under the title of the locked page while there is no Pro
  /// (not the lapsed one, see [lapsedText]). Null = the common one.
  final String Function(BuildContext context, {required bool hasAccount})?
  lockedText;

  /// `detail` is the line under "rescan everything"; `notice` is said before
  /// it, which then asks first. Null = the common line, and the rescan starts
  /// at once.
  final ({String detail, String notice}) Function(BuildContext context)?
  rescanTexts;

  /// A section of the About page while the source is registered. Sources that
  /// give the same one show it once.
  final ({String title, String text}) Function(BuildContext context)? about;

  /// How a Library folder of an account looks on the account's page, on the
  /// root page, at the head of its menu and in search results; `name` is the
  /// stored one. Null = a folder with its path (its child counts on the root
  /// page).
  final ({IconData icon, String title, String detail}) Function(
    BuildContext context,
    String folderKey,
    String name,
  )?
  folderRow;

  /// The words of removing a folder from the Library. Null = the common ones
  /// (the files stay at the server).
  final CloudFolderRemoveTexts Function(BuildContext context, String folderKey)?
  folderRemoveTexts;

  /// The line under Library on the account page while it has no folder. Null =
  /// the common one, which names "Add to library" of the ⋮ menu: a source with
  /// [rootIsLibrary] has no folder to use it on.
  final String Function(BuildContext context)? libraryEmptyText;

  /// Why the account has to sign in again and how, wherever the app says so at
  /// length. Null = the common lines about a refused password.
  final String Function(BuildContext context)? needsLoginText;

  /// Rows that replace "add folder" under the Library folders of an account.
  /// Called on every build: it watches a provider through [ref] and leaves out
  /// a row that cannot be used now. Null = "add folder" with the folder picker.
  final List<Widget> Function(BuildContext context, WidgetRef ref, String uid)?
  libraryAddRows;

  /// Only for a source of folders: above the folders of the root page of the
  /// account [uid], while that page has something. It sizes itself, and may be
  /// empty; rows under the folders are [folderInserts] at the root.
  final Widget Function(BuildContext context, String uid)? rootTop;

  /// Only for a source of folders: the whole root page of the account [uid]
  /// while it has nothing, in place of "empty folder" and of [folderInserts].
  /// It gets the height that is left, so it scrolls by itself.
  final Widget Function(BuildContext context, String uid)? rootEmpty;

  /// True = the root page lists the account's Library folders: one that left
  /// the Library is not shown, even while the source still lists it, and the
  /// page is read again when one is added.
  final bool rootIsLibrary;

  /// An empty folder below the root, in place of "empty folder". The rows of
  /// [folderInserts] still follow. Null = the common line.
  final ({String title, String message}) Function(BuildContext context)?
  folderEmptyText;

  /// The error page of the folder [folderId] below the root. Null, or an answer
  /// of null = the common words. Not asked for a failure that has its own page:
  /// offline, sign-in again, busy, a closed keyring.
  final ({String title, String message})? Function(
    BuildContext context, {
    required String uid,
    required String folderId,
    required SourceError error,
  })?
  folderErrorText;

  /// The line under an account's name in the list of accounts and in the sheet
  /// that changes the account, in place of its address. Null = the address; an
  /// answer of null = no line.
  final String? Function(BuildContext context, String uid)? accountDetail;

  /// Only for a source of folders: the words of the strip while the source
  /// limits its lists (a folder or a search). With them the strip also shows
  /// when reading the next page is limited, counts down [SourceError.retryAfter]
  /// and then reads on once by itself. A limited scan keeps the common words.
  /// Null = the common strip.
  final ({String title, String message}) Function(BuildContext context)?
  busyTexts;

  /// What to check when the source cannot be reached, on the notice and on the
  /// error page. Null = the common lines, which speak of the user's own server.
  final String Function(BuildContext context)? unreachableText;
}
