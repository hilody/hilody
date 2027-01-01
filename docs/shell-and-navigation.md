# Shell, navigation, and app screens

Read this when working on routing, desktop/mobile shells, back/tab navigation,
Now Playing and Queue UI, Home, First run, Search, cover theming, Android
edge-to-edge, or the Settings framework and general settings pages. Scope:
`lib/src/router/`, `lib/src/shell/`, and `lib/src/screens/` (Now Playing, Home,
First run, Search, Settings framework/root/appearance/about, `screens/plugins/`
routes). Related: [ARCHITECTURE.md](../ARCHITECTURE.md),
[playback.md](playback.md), [seek-bar.md](seek-bar.md),
[design-system.md](design-system.md), [platform.md](platform.md),
`docs/plugins.md`, and `docs/ai-ui.md`.

## Router and navigation model

`buildRouter` (`lib/src/router/app_router.dart`) builds `GoRouter` from
`ExtensionRegistry`:

- **`NavItem` (`lib/src/extension/state/registry_entries.dart`):** fields `id`,
  `path`, `icon`, `selectedIcon`, `label`, `order`, `mobileOrder`, `mobileTab`,
  `footer`, `pushed`, `parentId`, `sidebar`, `comingSoon`, `onSelect`,
  `isRootPath`, `childPrefix`. `isBranch` is true when
  `!pushed && parentId == null && !comingSoon && onSelect == null`.
- **Branches and validation:** each branch gets a `StatefulShellBranch` in
  ascending `order` with `Clip.none` (shells clip around branches so detail
  grounds bleed behind status bars/cutouts). Non-branch routes sit on the root
  navigator. `buildRouter` throws `StateError` if no branch exists, a live item
  lacks a route, a child names an unknown parent, or `firstRunRequired` is true
  without `/welcome`.
- **Nav order bands:** sidebar groups draw dividers when `order ~/ 100` changes
  (`lib/src/shell/ui/nav_groups.dart`); canonical table in
  [ARCHITECTURE.md#nav-order-bands](../ARCHITECTURE.md#nav-order-bands).
- **First-run redirect:** while `firstRunRequiredProvider`
  (`lib/src/screens/first_run/state/first_run_gate.dart`, true when
  `setupDoneProvider` is false) holds, all locations redirect to `/welcome`;
  when false, `/welcome` redirects to the first tab.
- **Flush and exit:** owned by `HilodyApp`'s `AppLifecycleListener` and
  `lib/src/router/state/app_flush.dart`; see
  [ARCHITECTURE.md#flush-and-exit](../ARCHITECTURE.md#flush-and-exit).

## Shells and layout lifecycle

`AppShell` (`lib/src/shell/ui/app_shell.dart`) is the sole place selecting
`DesktopShell` vs `MobileShell` via `FormFactor.of(context)`
(`KBreakpoints.desktop`). Pages remain shell-agnostic (`KPage`, `PageHeader`).

- **Post-frame player bootstrap:** nothing in `shell/` reads
  `playerControllerProvider` during `build`. `AppShell.initState` schedules one
  post-frame callback to read `playerControllerProvider`, attach
  `playerPhaseProvider`, listen to `playingCoverColorsProvider` via
  `ref.listenManual` for `syncAppCoverSeed` and to `systemAccentProvider` for
  `syncAppWallpaperSeed` (the first read opens a platform channel or D-Bus), and
  start `PlaybackNoticeListener` in the same callback so no startup notice is
  lost.
- **Mobile shell (`mobile_shell.dart`, `mobile_dock.dart`, `mobile_push_layout.dart`):**
  - `MobileDock` sits in `Scaffold.bottomNavigationBar` (`extendBody: true`),
    stacking selection slot, `MiniPlayer` and `KBottomBar` with keyed children
    to preserve state across block changes and rotation. `KBottomBar` renders
    only below `KBreakpoints.compactSheet` (after horizontal insets); wider
    mobile layouts omit it and navigate via `MobilePushLayout` / `MobileSidebar`
    (`mobileSidebarOpenProvider`).
  - A minimised web page ([plugins](plugins.md)) and the phone's chat
    ([ai-ui](ai-ui.md)) share a round 56 dp button at the end of the lowest row
    (`MinimisedButton`): beside the bar, else beside the mini player, else
    alone. With one thing a tap opens it; with two it wears their number and a
    tap fans them out, each with its name, over the dimmed app
    (`minimised_fan.dart`). A hold, "Xem thẻ" or Shift+F10 opens the cards over
    the app, above one bar (`minimised_cards.dart`): their count, "Đóng tất cả"
    (from two, asks first) and a ✕ that lies on the round button and only
    leaves. What is open is listed by `minimisedItemsProvider`, and where the
    chat is by `chatPlaceProvider`.
    Opened by the button, a fan icon or a card, the chat grows out of the
    button's place, as a web page does (the resting place in the dock,
    calculated from the window by `minimisedPlaceOf`); ✦, "Ask AI", Back from AI settings and a link slide it
    up.
    Minimised (⌄, a pull, Back while the AI is busy, a link) it shrinks into
    the button's place, from where a pull has left it. It slides down instead
    when nothing of it stays, on a window that is not a phone's, with the player
    panel open, over any page but the shell, and for a screen reader
    (`placeToShrinkInto`, `KPullPage.shrinksTo`).
  - The button marks what the chat's answer is doing (`MinimisedStatus`),
    also while a web page is in front of it: a turning ring while it answers
    and the chat is in front, a breathing dot while a web page is (always a
    still dot with animations off), a red dot when it needs the user, which
    also keeps the chat in front, and a still dot after a turn that ran
    unseen ended or failed. The label and the chat's card say the same in
    words, and "needs your OK" is announced once. A folded or hidden dock
    stops the ring.
  - Bottom-bar tabs (`mobileOrder`): Home, Library, Playlists, Online, Settings.
    Settings (`/settings`, `footer: true`) is the last shell branch. Its root
    page is a tab like the others (full dock, Settings lit, menu button; no
    selection panel, AI or Search). Pages below `/settings/…`, pushed from any
    tab, have no dock; only a plugin's page (`PluginPaths.isPluginPage`) keeps
    the round button. The shell reads its own
    `GoRouterState`, which follows a `push`
    (`currentConfiguration.uri` does not).
    Every `topBarActions` entry also shows in the mobile header.
    Search (`sidebar: false`, `mobileTab: false`)
    opens from the mobile header. When the keyboard opens, `MobileDock` goes
    `Offstage` (state kept, zero padding).
  - Scrolling down folds the dock (`dock_fold.dart`, `DockFold` around the
    shell's Scaffold): past 24 down the bar and the button slide away, the
    mini player drops into the bar's place and the selection becomes a 44 dp
    line (clear, count, play, menu); past 16 up, near the top or the end, a new
    page or a new button brings it back, and so does a minimised chat that
    starts to need the user's OK, also under a dragging finger. Only the user's
    vertical scrolls count.
    A finger down on the dock while the list still coasts stops it
    (`DockFoldTouches`) and brings the whole dock back until the next drag; the
    touch still does its own work.
    Nothing folds without a bar, with the keyboard or a screen reader on, under
    the web page (`KMorphSheet.isUpOf`) or while the chat page is up or on its
    way out; a chat that lands in the button brings a folded dock back. The blocks move by transform, so
    the dock keeps its height and pages their padding. `KDockFold` (`hilody_ui`)
    tells the dock, the selection line and `KFabMenu`. SnackBars go down and
    up with it, one gap above what still shows: `DockSlot` gives the Scaffold
    only that height (so their taps move too) and `DockBodyPadding` gives the
    page the whole dock's padding back.
  - Coming back from a page without the dock (a Settings sub-page, a plugin's
    page), its blocks rise from halfway to the screen edge and fade in
    (`KMotion.dockArrive`, 350 ms); a button that was already there stays. Only
    transform and opacity; at once with animations off.
- **Floating small player** (`appearance.small_player` = `bubble`; phone only):
  the dock has no card, and `router/ui/bubble_layer.dart`
  lays `BubblePlayer` over the root navigator from `MaterialApp.builder`, under
  one `KFloatingFloorScope`. The router keeps its place in the tree whatever the
  pill does.
  - It stands above every `KFloatingFloor`: the dock (outside `DockSlot`, so a
    fold lowers it), the chat composer and notice card, the `KFabMenu` button
    and SnackBars.
  - `bubble_visibility.dart` hides it under a `PopupRoute`, the lyrics screen
    and a `KPullPageRoute` shown as a box; `TopRoutes`
    (`GoRouter(observers:)`) tells what each navigator has on top. Also hidden
    while the sidebar is open, on the first run, and under a `KFloatingCover`
    (Now Playing until another page lies over it, an open menu or suggestion
    list, a large web page).
  - While a song loads, the progress ring around Play says so
    (`bubble_progress_ring.dart` + `KRingArcMotion` / `KRingArcPainter` of
    `hilody_ui`): a 28 % segment goes round
    and lands on the progress when sound comes (the rest of the ring is the same
    colour at `KRingArcPainter.trackAlpha`); a pause or error shows the
    progress at once. The button keeps its icon. A new song draws the old arc
    back. With animations off the loading ring is dashed and still.
  - While sound plays the pill's cover turns at the turntable's speed
    (`KRecordTurner`, `coverTurningProvider`); it stands where it is on pause,
    while the pill is hidden or something flies in its place, and with
    animations off. Flights and the change to the card start and end at its
    angle; the card stays upright.
  - A hold on the pill's cover walks `bubble_buttons` `none` → `next` → `both`,
    then turns it into the card. Where the card would not be on screen
    (`cardSlotProvider`, filled by `MobileShell`: below Settings, keyboard up,
    a page over the shell) `both` goes back to `none`. A hold on the card's
    cover (8–64 dp from its start edge, above the seek band) turns it into the
    pill with `none`; a hold elsewhere on the card still opens the queue. Screen
    readers have "Change style" and "Switch to bubble".
  - A change made by hand flies (`smallPlayerSwapProvider`,
    `shell/ui/small_player_swap.dart`, `KMotion.playerSwap`): ground and cover
    go to where the other form really is. A song ending, another page or cover,
    a turned phone, Now Playing or the sidebar drop the flight. With animations
    off, or a style set anywhere else, it changes at once.
  - A tap on the pill's cover goes through `shell/ui/open_now_playing.dart`,
    which never lets two Now Playing pages exist: with the shell on top it opens
    the panel; with a `NowPlayingRoute` or the open panel underneath it closes
    the routes above with `maybePop`, one at a time (a page may refuse); else
    (over the phone chat, an edit page) it pushes `NowPlayingRoute`.
  - With the pill, the shell's panel grows out of it
    (`shell/ui/mobile_player_panel_pill.dart`): collapsed it is the pill's own
    block (radius 28), widening from the start (`KPanelGeometry.edgeStart` 0,
    the card waits until 0.9), and the step to open is the window's height, so a
    pill near the top can still be pulled shut. The cover, Play and Next fly from the
    pill (a pill without Next: it comes in beside Play, `shared_flight.dart`), the texts fade in where the page has them,
    all cut to the panel, and there is no card progress line. Play's progress ring fades as its disc comes. A
    tucked pill comes out first. The pill is unseen
    (`nowPlayingCoverAwayProvider`) from the panel's first frame to its last,
    except under a page over the shell. Unseen, it is woken whenever the panel
    takes it or starts to move (`PanelPill.ready`): it takes the floor there is
    then and leaves a tuck made over that page, so the panel closes onto where
    the pill shows next. With no pill to measure the panel opens
    from the bottom edge.
  - `NowPlayingRoute` (`shell/ui/now_playing_route*.dart`) is a
    `KPullPageRoute` around `MobileNowPlaying`; the cover flies from the pill
    to the page and back (not with animations off, where the pill is unseen
    from the page's first frame). While it flies
    (`nowPlayingCoverAwayProvider`) neither the page's cover nor the pill is
    drawn, so there is always exactly one cover; the rest of the page, its
    title, artist and buttons too, stays on it. The page's cover draws the
    thumb the small players hold until its own picture is read
    (`TrackCover.thumbWhileLoading`), so the flight never lands on an empty
    box. Opening drops the focus, so a
    field underneath does not bring the keyboard back. Pull down, Back, Esc and
    minimise close it, and so do the end of the song and a desktop window.
    Its queue is the chat queue sheet. `nowPlayingPanelProvider` stays closed;
    if it opens, or the shell goes to another page, the route leaves.
  - A way from anything over the shell to a shell page ("Go to", song info, the
    queue, lyrics, translation and sound links, a playback notice) goes through
    `foundation/ui/leave_root_pages.dart`: `fromShell`, or a `LeavePages` given
    as `beforeNavigate`. It first leaves every page over the shell, because a
    shell page pushed over `/chat` duplicates the navigator keys; a page that
    asks first is waited for, and nothing is navigated if the user stays. With
    the shell on top it all runs at once. The chat's Settings links and the
    "Go to" of its queue do this only when it was opened from a
    `NowPlayingRoute`, even one that has left since; a chat opened straight
    over the shell goes there at once. The song menu (and the song info) of a
    song in an answer passes its own `LeavePages`, which also closes the player
    panel the chat was opened over.
  - Settings › Appearance › Mini player (`small_player_page.dart`, the row
    shows on the phone only) chooses the style and, for the bubble, the
    buttons, the tuck delay, the fade and whether the cover turns, also while
    tucked. Its sliders write when let go. While the fade one moves,
    `bubbleFadeTryProvider` overrides the stored fade and
    `bubblePillProvider` (the pill's `KFloatingPillController`) tucks the real
    pill; the delay one wakes it (`playback/ui/bubble_preview.dart`).
- **Desktop shell (`desktop_shell.dart`, `desktop_top_bar.dart`, `player_bar.dart`):**
  - Layout: `DesktopHistoryInput` wraps `DesktopTopBar`, main
    `Row[Expanded(Stack[Offstage(leftRegion), DesktopNowPlayingOverlay]), RightPanelHost]`,
    and `PlayerBar` (`CoverTintBackground` at `playerBarTintStrength`).
  - `RightPanelHost` (`lib/src/shell/ui/right_panel/right_panel_host.dart`)
    renders `RightPanelKind.queue` (`QueuePanel`) or `RightPanelKind.chat`
    (`ChatSurface`), persisted in `shell.right_panel` (`right_panel.dart`). Both
    Queue (`Ctrl+Shift+Q`) and AI chat (`Ctrl+J`) top-bar buttons and panels are
    unconditionally live in the public build; switching slides horizontally
    (instant under reduced motion). As a sibling of the left `Stack`,
    `RightPanelHost` stays interactive while desktop Now Playing covers the left
    region (`PanelSurface` in `lib/src/extension/` is unused legacy code).
  - Below threshold width in the left region, `DesktopSidebar` forces rail mode
    and dims its toggle. `SidebarBottomFade` fades the last 32 dp of the desktop
    list while there is more below and scrolls the keyboard focus above it. Across mobile/desktop resizes, `AppShell` hands chat
    between right panel and `/chat` (`chat_host_shell.dart`) and keeps
    `chatPageLocationProvider` synced (`nowPlayingPath` when mobile Now Playing
    is open).
  - Global desktop keys (`desktop_history_input.dart`,
    `desktop_playback_keys.dart`, `desktop_song_info_key.dart`): `Alt+Left/Right`
    and mouse Back/Forward walk `NavHistory`; on a page that takes its own Back
    (a `PopScope` on a step), Esc, `Alt+Left` and mouse Back do what its Back
    button does (`NavHistory.stepBack`), the top bar arrows do not. `Esc` closes a persistent
    notice, then the Queue, then Now Playing (`interceptEsc`; the mouse Back
    button skips the notice and the Queue,
    `interceptBack`); `Ctrl+F`/`Ctrl+K` open Search and focus its field (off
    while Now Playing covers the page or a dialog is up); `M`,
    `[`/`]`, `Ctrl+R`, `Ctrl+S` control mute, speed, repeat, and shuffle when no
    input/dialog/menu has focus.
- **Notices (`playback_notice_listener.dart`, `playback_loading_announcer.dart`, `repeat_notice_toast.dart`):**
  `PlaybackNoticeListener` wraps both shells and subscribes directly to
  `PlayerController.notices` (all online notices — `TrackFailed`,
  `PausedOffline`, `PausedRateLimited` countdown, `PausedNeedsConfig`,
  `PausedSourceBusy`, `SourceSlow`, `TrackSkipped` — are emitted live;
  `PausedNeedsConfig` on a `CloudOrigin` with a `kind` (without one there is no
  action) calls the shell's
  `openCloudAccountProvider(router)` (default `router.go('/online')`;
  `openCloudAccountNoticeOverride` in `lib/hilody.dart` pushes `cloudAccountPath`).
  A newer skip notice, or the stop notice, ends the skip bar before it, so
  bars never queue up behind each other. Song titles are cut at 40 characters.
  Pausing notices (`PausedOffline`, `PausedSourceBusy`, `PausedNeedsConfig`,
  `StoppedAtFailure`; up to two buttons: what fixes the song ("retry", "scan
  again", "allow"), then "next song") use `showAppSnackBarOn(persistent: true)` (Fluent
  close icon, no timeout) and close when `PlayerController.nowPlaying` resumes
  (`playing` flips true), moves to another entry, or empties the queue.
  `RepeatNoticeToast` replaces visible repeat toasts without calling
  `clearSnackBars` (which would drop removal-undo toasts).
  `PlaybackLoadingAnnouncer` speaks loading transitions once `shown` flips true.
  What is drawn follows `loadingVisibleProvider` (`play_mark_for.dart`): once
  on, it stays at least 650 ms unless sound is no longer wanted; labels follow
  `shown`.
  Every other play button (`KPlayButton`) uses the same ring and keeps its
  icon: a filled disc steps back to 79 % inside its own box and the ring runs
  on its old edge; a button without a disc gets a 32 dp ring.

## Leaving tabs, back order, and edge swipe

- **`leaveBranch` (`lib/src/shell/ui/leave_branch.dart`):** nav switches run
  through `leaveBranch`. Footer (Settings) pages pushed into the current branch
  (`foreignPushedCount`) and pages above them pop first, then the branch switch
  runs on the next frame (so `go_router` saves the tab's own location); regular
  cross-tab pushed pages stay. Pages with `onExit` (e.g. `AiPromptEditorPage`)
  confirm first and cancel the switch if kept. Newer taps supersede in-flight
  leaves. Desktop updates `NavHistory` and trims forward history.
- **Mobile Back order (`MobileShell` + `StableBackListener`):**
  1. Routes above the shell (lyrics screen, chat, dialogs/sheets/menus). With
     the chat page on top and no answer running, `MobileShell` closes it for
     good (`closeIdleChat`); else it leaves by the route's own Back.
     Then the plugin web page, when open ([plugins](plugins.md)): it covers the
     shell, so `MobileShell` and `SelectionBackScope` leave Back alone while
     their `TickerMode` is off. A minimised one takes no Back (its fan and its
     card stack are routes above the shell, so Back closes those first);
     `MobileShell` closes it before leaving the app from Home. A minimised chat
     is not asked about there.
  2. `MobilePlayerPanel.handleBack` (steps down one stage: queue -> Now Playing
     -> mini player).
  3. `returnToChatIfPending` (Settings opened from the phone chat returns to
     the chat).
  4. Open mobile sidebar (`mobileSidebarOpenProvider`).
  5. Expanded selection panel / branch navigator `maybePop` (popovers, filters,
     pushed pages, Folders levels).
  6. Tab root (`NavItem.atRoot`) -> Home; non-root `go` page -> tab root; at
     Home -> `SystemNavigator.pop()`.
  `StableBackListener` registers once so rebuilds/rotations never reorder it
  ahead of an expanded selection panel.
- **Edge swipe back (`packages/hilody_ui/lib/src/widgets/back_swipe/`, `back_swipe_gate.dart`):**
  Android/iOS only, on `KDetailPage` (never desktop, tab roots, library list
  tabs, Now Playing, lyrics, chat, dialogs, or sheets). `KBackSwipeZone` +
  `KBackSwipeRecognizer` accept single-pointer rightward touch/stylus drags
  outside Android's `systemGestureInsets.left`. Route-owned `KBackSwipeDrag`
  commits on velocity or half-width and handles `onExit` refusals post-frame.
  `KBackSwipeHost` forwards landscape cutout touches and checks `canSwipe`
  (false while selection panel is expanded and mounted, or while Back returns
  to chat via `chatReturnAt`).

## Cover theming, tint, and Android edge-to-edge

- **App colour source to app theme (`app_color_settings.dart`, `app_cover_seed.dart`, `app_wallpaper_seed.dart`, `lib/src/router/ui/app_theme_provider.dart`):**
  `app.color_source` picks the playing cover (default), the system wallpaper
  colour, or custom colours (optionally a separate dark one).
  `resolvedAppSeedProvider(brightness)` turns it into the seed, reading only the
  settings store and watching only the source in use, so a launch is themed at
  the first frame and a track change does not rebuild the theme on wallpaper or
  custom. No stored colour falls back to `hilodySeedArgb`.
  - Cover: `playingCoverColorsProvider` watches playing track ->
    `trackInfoProvider` -> `TrackArt.of(info)` (local `coverColorsProvider`
    first, else `remoteCoverColorsProvider` urgent), emitting `Pending`,
    `Found(CoverColors)`, or `None` (`cover_providers.dart`,
    `playing_cover_colors.dart`). `AppShell` calls `syncAppCoverSeed` to write
    `Found.colors.seed` to `app.coverSeed` (clearing on `None`, ignoring
    `Pending`), whatever the source in use.
  - Wallpaper: `AppShell` calls `syncAppWallpaperSeed` to write the accent to
    `app.wallpaperSeed` (clearing when unavailable, ignoring pending).
    `HilodyApp` re-probes on resume, only if the source is already open
    ([platform.md](platform.md)).
  - `HilodyApp` reads `appThemeProvider(brightness)` (family per brightness, so
    a seed change builds one `ColorScheme`; zero theme/button animation
    durations). Dark `app.pure_black` sets only base
    `surface`/scaffold/canvas to black while keeping tinted containers.
- **Cover tint (`CoverTintBackground` in `packages/hilody_ui/lib/src/widgets/media/`):**
  paints a contrast-checked diagonal gradient (<= 4 stops via
  `readableGradientStops`, 4.5:1 against `onSurface`/`onSurfaceVariant`) and
  exposes `KPageGround` so `KStickyBarSliver` continues the tint seamlessly.
  Used by Now Playing, lyrics screen, mobile queue strip, detail pages
  (`KPageBleed`), desktop `PlayerBar` (`playerBarTintStrength`), and the mobile
  `MiniPlayer` card, the floating pill and the block flying between them
  (`KFloatingBlock.tint` at `KFloatingBlock.tintStrength`, base
  `surfaceContainerHigh`); the panel's veil draws the same gradient
  (`blendedAlpha`), so the ground deepens to the page's as it opens. The player surfaces (all but detail
  pages) take their tint from `watchNowPlayingTint` (`app_color_tint.dart`): the cover
  palette on the cover source, else the theme's `primary`/`tertiary`.
- **Track art and misses (`lib/src/media/domain/track_art.dart`, `cover_providers.dart`):**
  song surfaces pass `TrackArt.of(info)` to `TrackCover` (local cover wins;
  remote covers load via `remoteCoverProvider`). Missing local covers report to
  `coverMissesProvider` (`CoverMissSink`, 60 s dedup, 256-entry buffer) for
  scanner re-extraction.
- **Android edge-to-edge:** `resolveEdgeToEdge` enables
  `SystemUiMode.edgeToEdge` on Android API 29+ (`edgeToEdgeProvider`,
  [platform.md](platform.md)); `hilodyOverlayStyle` makes system bars
  transparent with contrasting icons. Every bottom-reaching surface clears
  `MediaQuery.paddingOf(context).bottom` itself (list pages via `MobileDock` or
  `KPage`; sheets and full pages via bottom padding); detail grounds extend
  under status/cutout strips via `KPageBleed`.

## Now Playing, MiniPlayer, and Queue UI

- **Panel state (`lib/src/playback/state/now_playing_panel.dart`):**
  `NowPlayingPanelState` holds `{open, covered, queue, instant}` (`!queue || open`).
  `/now-playing` route does not exist; `nowPlayingPath`
  (`lib/src/screens/now_playing/now_playing_path.dart`) is only the synthetic
  chat location while mobile Now Playing is open.
- **MiniPlayer (`lib/src/playback/ui/mini_player.dart`):** shown on mobile when
  `hasCurrentTrackProvider` is true. `MiniCardDragRecognizer` arbitrates tap
  (open panel), hold (open queue; on the cover, switch to the floating pill),
  horizontal swipe (`MiniPlayerCarousel` via
  `neighboursOf`), pull up (panel drag), and pull down (`MiniPlayerVertical` ->
  `clearQueue`), yielding to `MiniSeekBand` and system gesture insets.
- **Mobile Now Playing (`mobile_player_panel.dart`, `lib/src/screens/now_playing/ui/mobile/`):**
  one continuous pull value (`KPullController` / `KPullScrollController`,
  tokens in `packages/hilody_ui/lib/src/tokens/k_panel_feel.dart`) transitions
  mini player, card or floating pill (0) <-> Now Playing (1) <-> `QueueStage` (2), flying
  cover/title/Play/Next via `FlightSource`. `KCoveredLayer` keeps pages
  mounted and moves them `Offstage` (with `HeroMode` off) once settled at >= 1.
  `MobileNowPlaying` has no header: a pull or the cover's screen reader button
  collapses it. `NowPlayingScrollPage` shows `CoverSwiper`, the lyrics where
  `nowPlayingLayout` draws them (on the other side of the cover, under the cover
  or under the title, else in the card; only one is built, and the cover's
  lyrics side only while turned, so hidden lyrics never trigger translation), the
  title row with the heart and ⋮, `NowPlayingSeekControls`,
  `NowPlayingSoundBar`, and `NowPlayingDeck` (a `KBottomDeck`: "Song info" opens
  the info page, "Next up" the queue, and where the lyrics are in the card a
  "Lyrics" page is added and shown first), pinned at the bottom, or the last
  scrolled block on a window under 480 high.

  The room left is shared by the gap over the cover, the cover and the deck's
  row (`nowPlayingLayout`): the cover gives up to 40 so the row grows to what
  `KBottomDeck.tallRowHeights` asks (at most 176), and where even the least
  does not fit the row stays compact, one line a page. The deck has no card:
  its pages are `DeckInfoPage`, `DeckQueuePage` and `DeckLyricsPage` under a
  name row that stands still. A tall page counts for itself what fits: the next
  songs as rows with cover and artist (`upcomingProvider`, name "Next up · n
  left"), two sharing the height where two rows do not fit, else one more fading
  under the system bar; what the app already knows of the song as tiles
  (`songCardDetailsProvider`, which refreshes nothing from a server and is read
  only while that page shows), a missing fact leaving no tile; album, genre and
  source take what the short facts, as wide as their text, leave; the lyrics page
  shows the sung line, its reading and translation and the next lines, or the
  first lines of lyrics without times, under the name "Lyrics without times"
  (`DeckLyrics`; `docs/lyrics.md`). Hiding the lyrics leaves
  the cover and the row as they are. The page keeps one watcher of the
  playing lyrics, so the automatic search runs in every case. With the
  lyrics on the cover (`NowPlayingCoverSides`; a cover of 192 or more, sharing
  the room like the card kind, the deck without a lyrics page) a tap or the
  cover's named screen reader action turns it, ⋮ "Show / Hide lyrics" does the
  same, and `lyricsCoverSideProvider` keeps the side over song changes. The
  lyrics side is `LyricsBody` (or the state with its action) over the cover
  decoded tiny, which blurs it once per song, under its own `KPullScope`
  (`pullAtEnd: false`) and `PrimaryScrollController`; a hold opens
  `LyricsScreen`, a swipe still changes the song.
  The cover swipe is one `CoverSwipe` (distance in covers, finish, return,
  pending skip and its give-up timer), owned by `MobileNowPlaying`, which tells
  it about track changes; cover and title listen and change only transforms and
  opacities. `SwipeNeighbours` takes the two neighbours from `neighboursOf`
  (where Previous and Next go; unknown draws the placeholder, none resists),
  keeps their covers built off screen, and holds them while a skip is pending.
  Past 25 % of the cover or a flick over 160 dp/s the slide finishes, then the
  skip is sent; a flick back against the side the cover is on returns it. The
  skip is also sent at once by a new touch (that drag then moves the new
  cover), by a timer where no frame is drawn, and when the page goes. With the
  lyrics side up the neighbours are its blurred ground. A skip that brings no
  new track returns after a moment, and a
  cancelled pointer (system Back) or a track change from outside puts the
  cover at rest. Reduced motion cross fades; the direction does not follow
  right to left. A swipe calls `previous()` (never a restart); the buttons keep
  their instant change. The title and artist ride along at 75 % of their width
  a song and fade; ♥ and ⋮ stand still. A song
  not read yet gets a short wait on a tap for its info, then a toast. Sleep
  timer, "Ask AI" (`askAiEntryProvider`) and "Add to playlist…" are rows of the
  ⋮ menu.

  A phone held sideways (`isLowLandscape`: Android or iOS, wider than high,
  under 500 high) shows cover and controls side by side without scrolling
  (`nowPlayingSideLayout`): the cover on the left (at most 42 % of the width),
  and a column of header (collapse, Lyrics, Queue, More), title with ♥, seek
  bar in a 48 dp slot and transport on the right. There is no deck or sound
  bar, and only "on the cover" draws lyrics. The full bleed takes the left half
  and fades to the right; arc and turntable draw the square cover. Where the
  window has no room for it, the page scrolls as upright.

  `appearance.now_playing_cover = bleed` (phone only) draws the cover from the
  top edge of the screen, under the status bar, as wide as the window, while the
  window is higher than it is wide (`NowPlayingBleed.drawnIn`, the window's own
  size). Otherwise it is drawn as the square kind in full. `nowPlayingLayout`
  keeps a gap of 8 and places the title where the square cover would, and the
  picture ends 8 above it (in a low window it is cropped and scrolls with the
  page, and the page ground comes in behind the status bar). In a window wider
  than 484, where the square cover no longer follows the width, the picture
  grows towards a square, to 63 % of the window's height at most, taking free
  height and the deck row's extra but never the room of the title, seek bar,
  buttons or compact deck. `NowPlayingBleed` tells `NowPlayingCoverBox`,
  `CoverSwiper` and the lyrics side of the cover; `KGroundFade` (the ground over
  the last 23 %, on the curve `NowPlayingBleed.coverage`) and `KStatusScrim`
  stand still over the swiped pictures. The status bar's icons follow the top of
  the cover (`coverTopColorProvider`), and with the lyrics side up the top
  counts as dark whatever the cover. The page reports them through `statusInk`
  and `MobilePlayerPanel` applies them up to half way to the queue, also under
  a sheet or a dialog, which never cover the status bar. They are the picture's
  only while the top edge of the page is
  under the upper half of the bar: pulled further down, the page behind is what
  shows there. An opaque page over the whole screen hides the panel and takes
  them back. The flight to the mini player or the queue strip starts from the
  whole picture with its shade; fade and shade go over the first 30 % of that
  way, and come in over the last 30 % of the way back.

  `appearance.now_playing_cover = disc` (phone only) is the square kind's
  layout and swipe with `KDiscCover` in the box: a record behind the album
  cover, its label the same picture (one decode). The pages of a swipe stand
  `discCoverStep` apart. The album cover is the flight's piece; the record goes
  over the first 30 % of a flight and comes back over the last, and on the way to
  the queue the strip's ground comes in only once it has gone.

  `appearance.now_playing_cover = turntable` (phone only) lays out the full
  bleed and then `nowPlayingTurntable`: a stage from the top edge
  (`NowPlayingTurntableStage`: the blurred cover as the ground, the slab, the
  record, the fade into the page, the tonearm and the status shade), ending on
  a whole pixel so the fade leaves no line at its foot, with no
  seek band under the title, the time row staying. Where the stage does not fit
  it is the full bleed, and the square in a window not higher than wide; where
  the lyrics under the cover or the title leave it no room they go to the card.
  The tonearm is the seek bar (`PlaybackTonearm`, see `seek-bar.md`). The
  records stand `turntableStep` apart in a swipe, and on both record kinds a drag
  past 25 % of the page's width changes the song (the ground cross fades, the
  slab stands still, the arm is lifted); while the arm is dragged a swipe does
  nothing. The label is the flight's piece: it turns the short way upright
  while its circle becomes the target's corners, loses the paused colour, ring,
  streak and hole over the first 30 % of the way and regains them over the last
  (`KRecordLabel`; the streak never turns), and is cut only at the top and
  bottom, where the page scrolls. The rest of the stage goes and comes like the
  disc's record, and the strip's ground waits for it the same way. With the
  lyrics on the cover the lyrics side covers the stage, and record and arm are
  not drawn.

  On both record kinds one `KRecordTurner` turns the labels (26° a second) only
  while sound plays, there is a song and the records are what is seen: not
  while paused or waiting, under the queue, during a flight, under a page that
  covers it, in the background, with the lyrics side up or with reduced motion.

  `appearance.now_playing_cover = arc` (phone only) is the full-width cover cut
  by the circle of `ArcGeometry`, with a soft shadow and a dark rim, the seek
  bar bent along it (`KArcSeekBar`), the text on the left and ♥ · Ask AI ·
  sleep timer · ⋮ on the right. `nowPlayingArcLayout` places them: spare height
  goes to the deck's row first (up to 82, with the lyrics page 144, at least
  78 / 96; 82 with the lyrics page below 160 % text), then to the cover (at most
  30 % of the width). The lyrics block,
  which on this kind stands over the title, is drawn for both "under the cover" and "under the title";
  where it does not fit they move to the deck, and where the text or column
  still does not fit the page is the full bleed (the square in a window not
  higher than wide). The sizes follow the text size, never the song. The text
  keeps 34 free under the arc and moves down with the bar (still under reduced
  motion). On the lyrics side of the cover the lyrics stop above the bar's
  touch band. A flight turns the round edge into the other shape
  (`arcFlightPath`); the rim and shade go and come as above. `LyricsScreen`
  (`lyrics_screen_route.dart`) pushes as `KPullPageRoute` on the root navigator and closes before collapse.
- **Desktop Now Playing (`desktop_now_playing_overlay.dart`, `lib/src/screens/now_playing/ui/desktop/`):**
  covers only the left region (sets `covered` after slide-in so left region
  goes `Offstage` + `ExcludeFocus`). `DesktopNowPlaying` cycles three
  `NowPlayingViewMode` views (`split`, `lyricsOnly`, `coverOnly`, session state
  in `nowPlayingViewModeProvider`) with `V`; `L` opens lyrics, `T` toggles
  translation (when `translateMenuAvailableProvider`), Up/Down step volume. `AutoHideController`
  and `NowPlayingChrome` (`whilePinned`/`pinFloating`/`holdPointer`) keep chrome
  visible during drags, menus, and modals.
- **Shared song menu (`now_playing_song_menu.dart`):** `openNowPlayingSongMenu`
  opens `openSongMenu` with a favorite button in the header and three tiles
  in order, Playlist, Sleep and Lyrics. Sleep shows the live countdown or
  track count when available. Lyrics opens for the song playing at tap time.
  Each tile opens a modal over the menu. Translate has a live subtitle and
  uses `translateMenuAvailableProvider` for availability (`T` on desktop).
  Phones also offer Hide or Show lyrics on the main page. “Lyrics in Now
  Playing…” moves to Advanced when there are more than five rows and opens
  `NowPlayingSettingsPage` at its lyrics row. Go to destinations close
  Now Playing via `beforeNavigate`. If song data is unavailable after one
  second, a short menu shows only rows that need no song data, including
  Sleep timer. Collapsing the player during the wait cancels the menu.
- **Shared Queue UI (`lib/src/playback/ui/queue/`, `lib/src/screens/now_playing/ui/queue_*.dart`):**
  `QueuePanel(host: QueueHost.sheet | QueueHost.panel)` receives
  `QueueRowMenu`, `QueueRowFavorite`, and `QueueRowSelection` hooks so
  `playback/` never imports `library/`. Uses `ReorderableListView.builder`
  keyed by entry id with optimistic `moveInView`, 1000-entry LRU
  `queueRowInfosProvider` (viewport ± 50), 70% swipe-to-remove
  (`KSwipeActions.remove`) with root undo toast, and entry-anchored
  `QueueSelection` (`queue_selection.dart`). `queue_row_menu.dart` verifies the
  entry is still queued before running actions. `TrackRowCover`
  (`track_row_cover.dart`) renders the shared playing overlay across songs,
  grids, online cards, and queue rows (hidden while selecting/selected). Saved
  queues are a live library nav item (`savedQueuesNavItem`, `docs/playlists.md`).

## Home, First run, and Search UI

- **Home (`lib/src/screens/ui/home_page.dart`, `lib/src/screens/home`):**
  hosts `HomeStatusSlot` and `HomeBody` (five shelves; reads in
  `docs/library.md`). Post-frame triggers `scanStartupWorkProvider` and checks
  day rollover (`homeRefreshProvider.checkDay()`) on mount and
  `AppLifecycleListener.onResume`. `homeSeeAllRoutes` nests child routes
  `home/added` (`?window=`), `home/memories`, `home/albums`, and `home/artists`
  as `KDetailPage` under `/` (Home `childPrefix` keeps Home selected).
- **First run (`lib/src/screens/first_run/ui/first_run_page.dart`):** single-page
  setup at `/welcome` (Android permissions refreshed on `onResume`, appearance,
  library tabs, music folders via `applyFirstRunDefaults`, cloud, exclusions).
  Finishing reads providers before the first await because `setupDoneProvider`
  triggers router redirect and disposes the page.
- **Search (`lib/src/screens/search/`):** searches what the Library shows
  (reads: [library.md](library.md) § Track search).
  - *Ways in:* the header magnifier (every desktop page but Settings; mobile
    root pages but Search and Settings) and `Ctrl+F`/`Ctrl+K`. Both shells bump
    `searchFocusProvider` so the field takes the focus and selects its text,
    unless a page covers the search.
  - *Routes (`search_routes.dart`):* `/search` is the search screen on both
    shells, with the whole history while nothing is typed. On mobile its `←`
    runs the system Back (the shell goes Home).
  - *Screen (`local_search_view.dart`):* one read 150 ms after the last key;
    the old results stay until the new songs arrive, albums and artists follow.
    Chips All / Songs / Albums / Artists; albums and artists stop at 200 with a
    line saying how many match. History (shared with online search) is written
    on Enter, a history row, play, shuffle, or opening a result, never on
    typing. A pointer on the body drops the field's focus first, so a return
    from a card or a row menu brings no keyboard.
  - *Keys:* `↓` in the field goes to the first row, `↑`/`↓` move between rows
    (`rowFocusNodes`), `↑` on the first returns to the field. `Esc` clears the
    field; on an empty field it goes back one step (`KBackIntent`, the shell
    answers it), and a held `Esc` stops at the clearing.

## Settings framework, general pages, and plugin screens

- **Framework (`lib/src/screens/settings/settings_routes.dart`, `settings_scaffold.dart`):**
  `SettingsPaths` defines `/settings/*` routes (all sub-pages use `KDetailPage`
  with `parentPath` fallback and return to chat first via `returnToChatIfPending`).
  `SettingsScaffold` shows `settingsSaveFailingProvider` banner on every page
  and supports `?section=<id>` reveal (`revealable: true`, requires
  `buildAll: true`, scrolls/pulses `KRevealTarget` once `revealReady` and settle
  complete). `AiPromptEditorPage` installs `onExit` via `promptEditorGuardProvider`.
- **Root (`settings_root_page.dart`):** four `SetupCard` blocks plus
  `extensionRegistryProvider.settingsSections` (`SettingsSlot.end` blocks after
  them; `SettingsSlot.edition` rows replace the Hilody Pro row above About,
  `SettingsSlot.integrations` rows replace the Integrations row),
  `appEditionProvider` (follows the license), audio permission alert,
  plugin attention dot (`pluginAlertsProvider`/`updatesProvider`), and
  `watchPluginRestore(ref)` (`lib/src/screens/plugins/common/restore_trigger.dart`).
- **Data and storage (`data/data_settings_page.dart`, `/settings/data`):** one
  `SetupSection` per block, one `StoredDataRow` (`data/stored_data_row.dart`)
  per kind of data. A kind is a `StoredData` (`foundation/domain`) opened as a
  `Provider<StoredData>` by the module that owns it; a new block is one more
  element of the page's `children`. The library, playlists and history row is
  the database's pages in use (`DatabaseUsage`) less what the rows of the
  caches inside it measured, so no cache is read twice; a clear measures again
  only the rows it can change. Total sums what could be measured. Covers taken
  from the music cannot be cleared while a scan or a re-extract runs, chosen
  covers have a destructive question, and the dictionaries row exists only
  while one is downloaded. The first block opens **Export to a file**
  (`data/export/`, `/settings/data/export`): the boxes and their counts, then
  the progress, result or error of the one export of the app
  ([backup.md](backup.md)). **Import from a file** under it (`data/import/`,
  `/settings/data/import`) opens the file dialog of the system first; the page
  then shows what the file holds, and the progress, result or error of the one
  import of the app. The address without a file goes back to the data page. The
  streamed music block after it
  (`data/stream_cache_section.dart`) holds the
  [stream cache](stream-proxy.md#the-stream-cache): its size, the limit picker
  (asks before a limit that deletes songs) and, in a window without the folder,
  both locked. The last block, Music files, opens `/settings/data/unreadable`
  (`data/unreadable_files_page.dart`): the files and folders the scan could not
  read ([library-scan.md](library-scan.md)).
- **Appearance (`appearance_settings_page.dart`):** `ThemeLanguageRows`,
  `AppColorRow` (colour source picker), pure
  black (hidden in Light), motion toggle, fonts (`/settings/appearance/fonts`,
  `docs/fonts.md`), text scale (`textScaleSteps`), seek bar
  (`/settings/appearance/seek-bar`, [seek-bar.md](seek-bar.md)), lyrics style
  (`/settings/appearance/lyrics-style`), on the phone the mini player
  (`/settings/appearance/small-player`) and Now Playing
  (`/settings/appearance/now-playing`, [lyrics.md](lyrics.md)), desktop
  window-frame placeholder, and `LibraryTabsSection`.
- **About (`about_settings_page.dart`):** edition header, `hilodyLicenseId`,
  open-source licenses, and `nativeVersionsProvider`.
- **Plugin screens (`lib/src/screens/plugins/`):** mounted under `/settings/plugins`
  via `buildPluginsRoute()` (`PluginPaths`: `store` with `?kind=`,
  `repositories`, `p/:installId`, `p/:installId/logs`), covering store browse,
  package install/inspect (`plugin_package_screen.dart`), config forms
  (`config/`), plugin detail/repair/update/remove, repos, and logs. Both
  `SettingsRootPage` and `StorePage` invoke `watchPluginRestore`. Security,
  runner, and store state invariants live in `docs/plugins.md`.

## Settings keys

Declared in `appearance_settings.dart`, `display_settings.dart`,
`app_cover_seed.dart`, `app_color_settings.dart`, `app_wallpaper_seed.dart`,
and `right_panel.dart` (`library.number_style` in
`display_settings.dart`: `docs/library.md`):

| Key | Setting / Provider | Default / rules |
|---|---|---|
| `app.coverSeed` | `appCoverSeedSetting` / `appCoverSeedProvider` | `null` (internal ARGB `0..0xFFFFFFFF`, synced by `AppShell`) |
| `app.color_source` | `appColorConfigSetting` / `appColorConfigProvider` | `AppColorKind.cover` (`cover`, `wallpaper`, `custom`), with `customLight`, `customDark`, `separateDark`, `lastImage` (the image source to go back to); unreadable = default |
| `app.wallpaperSeed` | `appWallpaperSeedSetting` / `appWallpaperSeedProvider` | `null` (internal opaque ARGB, synced by `AppShell`) |
| `app.theme` | `themeChoiceSetting` / `themeChoiceProvider` | `ThemeChoice.system` (`system`, `dark`, `light`) |
| `app.language` | `appLanguageProvider` | Device locale (`vi`, `en`), fallback `en` |
| `app.pure_black` | `pureBlackSetting` / `pureBlackProvider` | `false` (AMOLED black base surface in dark mode) |
| `app.motion` | `motionSetting` / `appMotionProvider` | `true` (`false` disables animations and transitions) |
| `app.text_scale` | `textScaleSetting` / `appTextScaleProvider` | `100` (snapped to `textScaleSteps`: `80..150`) |
| `appearance.now_playing_cover` | `nowPlayingCoverSetting` / `nowPlayingCoverProvider` | `square` (`square`, `bleed`, `arc`, `disc`, `turntable`; an unknown name is `square`) |
| `appearance.small_player` | `smallPlayerSetting` / `smallPlayerProvider` | `card` (`card`, `bubble`) |
| `appearance.bubble_buttons` | `bubbleButtonsSetting` / `bubbleButtonsProvider` | `none` (`none`, `next`, `both`) |
| `appearance.bubble_hide_after` | `bubbleHideAfterSetting` / `bubbleHideAfterProvider` | `3` seconds; `0` never; else the nearest of 2 3 4 5 7 10 15 |
| `appearance.bubble_fade` | `bubbleFadeSetting` / `bubbleFadeProvider` | `40` percent, `0..80` in steps of 10 |
| `appearance.bubble_turn` | `bubbleTurnSetting` / `bubbleTurnProvider` | `true`: the cover turns while a song plays |
| `appearance.bubble_turn_tucked` | `bubbleTurnTuckedSetting` / `bubbleTurnTuckedProvider` | `false`: also while the pill is tucked |
| `appearance.bubble_place` | `bubblePlaceSetting` / `bubblePlaceProvider` | right edge, height `0.72`; written when the finger lifts |
| `shell.right_panel` | `rightPanelSetting` / `rightPanelProvider` | `RightPanelKind.closed` (`closed`, `queue`, `chat`) |
