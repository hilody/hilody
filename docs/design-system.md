# Design system (`packages/hilody_ui`)

Read this file when building or reviewing UI in `hilody-community` or adding
shared widgets to `packages/hilody_ui`. `hilody_ui` is a pure Material 3 design
system package (`package:material_ui/material_ui.dart`) that imports nothing
from `package:hilody/`. General Dart rules live in
[docs/code-standards.md](code-standards.md).

## Core rules and Material widget ban

- **Never use raw Material controls outside `packages/hilody_ui`** (gated by
  `tool/check_reuse`: `raw-control`, `raw-menu`, `raw-text-field`, `raw-dialog`;
  `Scrollbar` and the choice mark are enforced in code review).
  Banned outside `packages/hilody_ui`:
  - `Switch(`, `Checkbox(`, `Radio(`, `Slider(`
  - `TextField(`, `TextFormField(` (use `KTextFieldRow` or `KFilterField`)
  - `MenuAnchor(`, `PopupMenuButton(`, `DropdownButton(`, `DropdownMenu(`,
    `showMenu(` (use the shared menus and pickers)
  - `FilterChip(`, `ChoiceChip(`, `SegmentedButton(`
  - `ListTile(`, `SwitchListTile(`, `CheckboxListTile(`, `RadioListTile(`
  - `Scrollbar(`, `RawScrollbar(`
  - `showDialog`, `showModalBottomSheet`, `showGeneralDialog`
  - `Icon(KIcons.check)` used as a choice mark
  - Plain `IconButton` (use `KIconButton`; reserve `IconButton.filled` and
    `IconButton.filledTonal` with a local style for filled/tonal discs, and
    `IconButton.outlined` with a hairline `outlineVariant` border and
    `KRadius.sm` corners for the icon-only main action in the head of a sheet
    or dialog, e.g. the pick button of the Cover sheet)
- **Intent parameters only:** pass semantic state (`multi`, `selected`,
  `partial`, `destructive`, `enabled`, `fallback`, `onChanged: null` = locked)
  to `hilody_ui` widgets, never appearance overrides ("showCheck",
  "checkOnLeft", `tint`, `iconColor`).
- **Reduced motion (`app.motion`):** widgets honour
  `MediaQuery.disableAnimationsOf` internally (and `KSpring.animateTo` jumps to
  target). Because Flutter routes ignore `disableAnimations`, `buildHilodyTheme`
  wraps transitions in `KPageTransitionsBuilder` and every route-opening helper
  (`showKDialog`, `showKSheet`, pickers, popovers, layered menus, slider sheets)
  passes `KMotion.routeAnimationStyle(context)`. Any new route helper in
  `hilody_ui` must do the same.
- **Modal surface selection (`FormFactor`):** `hilody_ui` picks the modal
  surface from `FormFactor` alone (`FormFactor.mobile` < 1200 dp,
  `FormFactor.desktop` ≥ 1200 dp) — never from `KBreakpoints.compactSheet`
  (600 dp) and never at a call site. Width picks the layout only: whether a
  feature exists is asked of `platform/`, and keys follow the kind of device:
  - `FormFactor.mobile`: always a bottom sheet (portrait and landscape alike,
    capped horizontally at `KLayout.sheet` = 640 and centred on wider viewports).
  - `FormFactor.desktop`: an anchored panel (`showKAnchoredPanel`) when opened
    from a laid-out anchor, a centred dialog card (`kShowDialogCard`) without
    an anchor, or a side sheet (`showKSideSheet` / `showKAdaptiveSheet`) for
    customise/options sheets.
  - Explicit exceptions: compact anchored dropdown menus
    (`SelectionPickerPresentation.anchored`, `showKSortPopover`) stay anchored
    on both shells; question/confirmation dialogs opened from a sheet or menu
    (`SelectionPickerPresentation.dialog` / `showKDialog`) stay a centred dialog
    on both shells so a second sheet never stacks over a sheet (some menu
    confirmations close the menu first; in-flow confirmations such as
    `showAlreadyInPlaylistDialog` open over the active sheet and return to it
    on cancel).
  - **Stacked modals (general rule — mobile Mochy & desktop Type B):** a sheet
    or centred dialog opened from another modal opens as a stacked child of it,
    sharing a single scrim while the parent recedes behind it:
    - **Mobile stacked child sheets (`KStackedSheetRoute`, `showKSheet(stacked: true)`,
      `showKLayeredMenu(stacked: true)` / `KMenuSubSheetRoute`):** applies to
      menu sub-pages, lyrics source modal and picker from menus, custom cover
      from album/artist/playlist menus, Sleep timer and Translate lyrics from
      ⋮ Now Playing, Add to playlist from every menu (with New playlist stacked
      over the picker), Translate sub-pages and Model/Style picker (up to 4
      levels deep; non-root Translate sub-pages use `KSheetBackHeader`), lyrics
      picker Preview and Search sources, and Chat AI queue sheet → row menu /
      selection menu / Add to playlist (via `kRouteIsSheet(context)`).
      - **Parent recede:** anchored at top-centre, the parent scales to
        `KModal.sheetRecedeScale` (`0.9`), translates vertically so its top edge
        peeks `KModal.sheetPeekHeight` (`24 dp`, revealing the parent's grip)
        above the child's measured top edge, blends its fill from
        `KModal.sheetSurface` to `KModal.sheetRecedeSurface`
        (`surfaceContainerHigh`), and excludes pointer hits, focus and semantics
        while covered. At depth ≥ 2, only the immediate parent behind the front
        sheet peeks; deeper ancestors fade to opacity `0`. A stacked child caps
        its height at
        `screenHeight - topInset - KModal.sheetStatusBarGap (6 dp) - KModal.sheetPeekHeight (24 dp)`.
    - **Desktop dialog-over-dialog (Type B · stationary, `KDesktopDialogStackMixin`
      & `KDesktopDialogRecedeHost`):** applies when any centred desktop dialog
      (`showKDialog` / `kShowDialogRoute`, `showKSheet` on desktop,
      `KMenuRoute`, `showKOverlayPage` box) opens over another active centred
      desktop dialog (e.g. menu dialog → Song info 620, Lyrics 440, Custom
      cover, Translate lyrics, Add to playlist → New playlist):
      - **Single scrim:** only the bottom dialog draws `KModalScrim.dim`;
        stacked child dialogs use `KModalScrim.none` (transparent yet outside
        click still dismisses only the child).
      - **Stationary parent recede:** staying centred, the covered parent scales
        to `KModal.dialogRecedeScale` (`0.95`) around its centre, shifts its
        card fill to `KModal.dialogRecedeSurface` (`surfaceContainerHighest`),
        and dims interior content to `KModal.dialogRecedeOpacity` (`0.55`).
      - **Isolation and focus:** covered parents exclude pointer hits, focus and
        semantics; closing the child restores focus to the trigger control. Esc,
        outside click, and ✕ close only the child; finishing an action closes
        both and runs once. Reduced motion jumps straight to the final receded
        state with no tween.
      - **Unchanged:** desktop menu side submenus (Advanced, Go to, Copy) still
        open beside the menu dialog (`KMenuLayers`), not as Type B stacked
        dialogs.
    - **Exceptions that keep closing the parent first:**
      - Confirmation / destructive dialogs opened from a menu (Remove from
        library?, Unfavorite online song?, Delete playlist / saved queue /
        history / cloud folder / chat / split rules).
      - Sequential flows where the parent is only an entry step (install
        plugin/skin from link or file → package install screen → install problem
        dialog, multi-page online Save as playlist / Add to library progress
        dialog, Edit / Duplicate playlist from a playlist menu, and anchored
        Sort / Top-N dropdowns → dialog).
      - Non-modal menu actions (Play next, Add to queue, Select) still close the
        menu before running.
      - In-flow questions inside an open picker (`showAlreadyInPlaylistDialog`,
        `confirmAutoMode`, `showAddChoiceDialog`) stay centred dialogs over the
        active picker and return to it on cancel.
  - **Mobile bottom sheets** (`showKSheet`, picker frames, menus and
    `showKAdaptiveSheet`) measure the grip, body and bottom padding together.
    Let a short body shrink-wrap. Pin the header and footer around a flexible,
    scrollable list. The sheet fits content through 60% of the window height.
    Longer sheets open at 60% and can expand to their content, at most to
    32 dp below the status bar, subject to the stacked child cap above. If 60% cannot fit the 24 dp grip
    plus 304 scaled dp for the header, three rows and footer, or would reach
    the cap, only the full stop is available. A busy or non-draggable long
    sheet uses full height while the list remains scrollable.
    - Pull up anywhere to restore a displaced sheet, expand it, then scroll.
      Pull down to scroll to the top, collapse, then move the route. Each
      movement passes its remaining distance to the next step. A release
      above 700 dp/s chooses the stop in that direction. Otherwise the
      nearest stop wins. A gesture starting above low can only change stops.
      Starting at low or on a single-height sheet, pull past halfway or
      flick down over 700 dp/s after moving at least 12 dp to dismiss.
      Scrolling the list first rules out dismissal by speed alone.
      A `KSheetDiscardGuard` in the body with unsaved choices makes the
      sheet spring back and ask first; Back, the scrim and Cancel do not
      ask.
      Inertia, wheel input and focus changes leave the stop alone.
      The grip exposes expand or collapse alongside dismiss.
    - Window changes preserve the selected stop. Keyboard-aware sheets rise
      by the keyboard height, up to the full cap, and return to the stop on
      close. Late content waits for the finger to lift before entering
      two-stop mode and chooses a stop at least as high as the current sheet.
      Set `keepHeight: true` only for in-place navigation such as folder
      levels. The body receives a minimum height until the window resizes.
      Keep its content at the top and its footer at the bottom.
    - Reserve `fixedHeight: true` for a single stable viewport, such as
      the lyrics picker, chat queue or cover picker. Only fixed mobile sheets
      use `maxHeightFraction`. They still support dragging to dismiss.
      On desktop `showKSheet` opens `kShowDialogCard` with `maxWidth`
      (default `KLayout.sheet`) and `desktopMaxHeight` or the existing
      fractional cap. Dialogs have no stops or drag gesture.
  - Pickers (`showSelectionPicker`, `showMultiSelectionPicker`,
    `showSliderSheet`, `showPreviewCardPicker`) share `showPickerFrame`.
- **Row tint edges (`KRowEdgesScope`):** modal hosts (`showKSheet`,
  `showKDialog`, pickers, menus) provide `KRowEdgesScope` (`fullBleed` for
  bottom sheets, `inset` for dialogs and anchored panels); choice rows in a
  setup card go inside `SetupChoices`. `SelectionRow`,
  `KListRow`, and menu rows read it; call sites never pad or round a row tint.
  Use `kHostIsSheet(context)` when adapting layout to sheet vs dialog/panel.
- **Dialog width (`showKDialog`):** `maxWidth` is the card width. The card is
  exactly `maxWidth` whatever its content (no shrinking to an empty field, no
  growing with a pasted link), narrower only when the window minus the
  dialog's side insets (40 each by default) is. Default `KLayout.dialog` (440).
- **Full pages** over the whole app go through `showKFullPage` (root
  navigator, Esc closes like Back); the page draws its own ground and safe
  area.
- **Notices** (something to say, nothing to decide) use `showNotice`.
- **Dialog titles:** a question and a notice keep the default `AlertDialog`
  title; a dialog with choices or fields uses `KFormDialog`.
- **Dialog buttons:** the two-button foot of a dialog uses Material buttons;
  `KModalButton` is for a button in the body of a modal and for the full-width
  main button on the phone.
- **Input dialogs** use `KInputDialog` inside `showKDialog`. On mobile with
  the keyboard open, the card fills the safe area above the keyboard when the
  title, one field and the actions would no longer fit. The title and actions
  share the top row while the fields scroll. Desktop keeps the card.
- **Text field ring:** the theme draws a 2 dp border while a field is focused
  (`primary`) or in error (`error`). A `collapsed` field inside its own frame
  sets `focusedBorder: InputBorder.none`.
- **Modal scrims (`KModalScrim`) and surfaces (`KModal`):** every modal host
  draws its barrier from these alpha levels over `ColorScheme.scrim` (never
  hardcoded black or the Material 0.54 default):
  - `none` (`0`): anchored panels (`showKAnchoredPanel`), sort popovers,
    stacked child sheets (`showKSheet(stacked: true)`, `KMenuSubSheetRoute`),
    and stacked desktop child dialogs (`KDesktopDialogStackMixin` — transparent
    yet dismissible so the stack shares the root modal's single scrim).
  - `light` (`0.32`): root bottom sheets (`showKSheet`, `showKAdaptiveSheet`,
    mobile `KMenuRoute`) and side sheets (`showKSideSheet`).
  - `dim` (`0.45`): root centred dialogs (`showKDialog`, dialog cards, desktop
    layered menus, sort dialog), overlay page boxes (`showKOverlayPage`) and
    the fan of minimised things.
  - `deep` (`0.88`): cards that float on the app with no surface of their own
    (the cards of minimised things and their bar).
  Bottom sheets have a single standard surface (`KModal.sheetSurface`,
  `KModal.sheetShape`, capped horizontally at `KLayout.sheet` = 640 and
  centred on wider screens) plus the mobile stacking tokens
  (`KModal.sheetRecedeScale`, `KModal.sheetPeekHeight`,
  `KModal.sheetStatusBarGap`, `KModal.sheetRecedeSurface`) and desktop Type B
  stacking tokens (`KModal.dialogRecedeScale`, `KModal.dialogRecedeOpacity`,
  `KModal.dialogRecedeSurface`); there is no separate glowing modal variant.
- **Dialog entrance motion (`KMotion.dialogIn`):** every centred dialog
  (`showKDialog` and dialog cards) fades and scales in from `0.96` to `1.0`
  over `160 ms` (`KMotion.dialogCurve`), and opens immediately at full size
  with no scale when reduced motion is active.
- **Modal Esc, focus return, busy lock, and close-once:**
  - Every modal host (`showKDialog`, `kShowDialogCard`, `kShowBottomSheet`,
    `showKSheet`, `showKAnchoredPanel`, `showKSideSheet`, `showKAdaptiveSheet`,
    `showKOverlayPage`, `showKLayeredMenu`, `showKSortDialog`,
    `showKSortPopover`) wraps its route in `KModalEscScope` (non-repeating Esc,
    honours `KEscClaim` so an open `KHelpIcon` popover closes alone without
    dismissing the enclosing modal, preserves `autofocus` fields, and avoids
    focusing child controls or drawing focus rings on mouse-opened panels) and
    accepts `FocusNode? returnFocus` to restore focus to the trigger on close
    while attached and focusable.
  - Core hosts (`kShowBottomSheet`, `showKSheet`, `kShowDialogCard`,
    `showKDialog`, `showKAnchoredPanel`, `showKSideSheet`, `showKAdaptiveSheet`)
    accept `ValueListenable<bool>? busy` backed by `KBusyModalScope`: while true,
    Back, scrim taps, Esc, bottom-sheet drag/fling (on both content and
    `KSheetGrip`), and `DraggableScrollableSheet` min-extent dismissal are
    blocked, and `KSheetGrip` hides its dismiss action. Close buttons (✕) and
    custom dismiss actions at call sites are opt-in: they must read
    `KBusyModalScope.of(context)` to disable themselves (or route through
    `Navigator.maybePop`); calling `Navigator.pop` directly bypasses the lock.
  - `KModalCloseOnce.requestModalClose([Object? result])` pops the modal route
    at most once with an optional `result`; if another route covers the modal
    (including a second cover arriving before the deferred pop runs), the
    request stays pending and retries when uncovered, and never pops a route
    that has already been dismissed.

## Tokens

All visual tokens live under `packages/hilody_ui/lib/src/tokens/` and
`packages/hilody_ui/lib/src/icons/k_icons.dart`:

| Token class | Purpose |
|---|---|
| `KSpace` | 4 dp spacing grid (`x1`..`x10`), paired with `KGap` for gaps between siblings |
| `KRadius`, `KShape` | Corner radii (`xxs`..`xl`, `floating`, `full`) and `KShape.of(radius, continuous:)` |
| `KIconSize` | Role-based icon sizes (`xs`, `sm`, `md`, `lg`, `xl`, `hero`); never numeric literals |
| `KLayout`, `KBreakpoints` | Container widths (`readable`, `settings`, `dialog`, `dialogWide`, `sheet`, dropdown/picker bounds), target sizes, shelf card widths, and the sole width thresholds (`desktop = 1200` for form factor / modal surface selection, `compactSheet = 600` for mobile dock, split preview, and overlay page, `lowHeight = 500` under which a landscape phone gets the sideways Now Playing and lyrics screen: `isLowLandscape`) |
| `KModalScrim`, `KModal` | Modal barrier alphas (`none`, `light`, `dim`, `deep` over `scheme.scrim`) and per-surface modal shapes, radii and fills |
| `KMotion`, `KSpring` | Durations, curves, `routeAnimationStyle`, and spring physics (`snappy`, `gentle`, `bouncy`) |
| `KPanelFeel` | Now Playing panel and pull-down page physics and opacity windows |
| `KFont` | Monospace font family (`KFont.mono`, `KFont.monoFallback`) for literal inputs |
| `KIcons` | Single icon registry for the whole app: Fluent System Icons |

Text sizes always come from `Theme.of(context).textTheme` roles (never
`fontSize:` literals).

## Need X -> use Y

| Need | Use (`packages/hilody_ui`) |
|---|---|
| Page shell and header | `KPage`, `KPage.slivers`, `PageHeader`, `KDetailPage`, `KDetailTitle` |
| Header that stays over a scrolling body; the page's side gutter | `KPageFrame`, `KLayout.gutterOf` |
| Plain icon button / overflow menu | `KIconButton`, `KMoreButton`, `KToggleIconButton` |
| Download / update / retry / delete at the end of a downloadable row, with its progress ring and cancel | `KDownloadButton`, `KDownloadButton.running` |
| Switch or switch row | `KSwitch`, `KSwitchRow` |
| Single or multi choice row / picker | `SelectionRow`, `SelectionRow.media`, `KCheckMark`, `showSelectionPicker`, `showMultiSelectionPicker` |
| A choice row with a hold or a context menu | `SelectionRow(onLongPress:, customSemanticsActions:)` inside a `KContextRegion(longPressOpens: false)`; the hold is for touch and pen (`kHoldDevices`), an icon button's too with `touchHoldOnly` |
| A row that opens a further choice and shows the current value at its end | `SelectionRow.action(detailAtEnd: true, opensMore: true)` (value in `subtitle`; at least 48 tall on both shells) |
| A panel of rows of your own (sheet on the phone, anchored panel on desktop) | `showPickerFrame` |
| 2-4 always-visible mutually exclusive values | `KSegmented` (`compact: true` when it shares a line with its name; `KSegment.icons` draws a choice as its set of buttons), `KSegmentedOutlined`; one named option of a tuning block: `KSegmentedRow`, a block of them: `KSegmentedRows` |
| Wrapping filter chips | `KChip`, `KChipLine`, `KChipEditor` |
| Context or skill chip of a chat message | `KContextChip` (`tone: context` or `skill`) |
| Suggestions while typing, above a field | `KSuggestionList` inside `KSuggestionAnchor` |
| Preview card choice (theme, seek style) | `showPreviewCardPicker`, `KSeekStyleCard` |
| A style among many, on a settings page (lyrics style, seek bar, Now Playing) | `KPreviewStrip` (one row, `KCheckMark` under each card, arrows on desktop); "see all" is `KPreviewCardGroup(tiles: true)` |
| Generic list row / settings rows | `KListRow`, `SetupSection`, `SetupPathRow`, `SetupRowFrame`, `KLockedRow`, `KDependentRows`, `KDisclosureHead` (the head of a block that opens in place), `KRevealScope` / `KRevealTarget` |
| Library media row / grid / shelf | `KMediaCard`, `KMiniMediaRow`, `KGridCard`, `KCollectionGrid`, `KShelf`, `KShelfBlock` |
| A menu bar action that loads first | `KMenuAction.onLoad` (spinner in the slot, failure said over the menu) |
| Collection sort / filter / detail / menu | `KListSortFilterBar`, `KFilterField`, `showKSortDialog`, `showKSortPopover`, `KDetailHero`, `KDetailLayout`, `showKLayeredMenu` |
| One page per tab, swiped on mobile, under a tab bar | `KTabPager` (the caller holds `selectedIndex`; `position` drives the underline) |
| Multi-select action bar | `KSelectionPanel` |
| A floating control above the mobile dock (it drops when the dock folds) | `KDockFollow` around it |
| Fast scrolling on long lists | `KFastScroller` (thumb, group bubble, jump sheet, desktop type-ahead) |
| Dialogs, confirmations, sheets, side sheets | `showKDialog`, `confirmAction`, `KDestructiveButton`, `showKSheet`, `showKAnchoredPanel`, `showKSideSheet` / `showKAdaptiveSheet`, `KBusyModalScope`, `KModalCloseOnce` |
| Pull-down full-screen pages (Now Playing, chat) | `KPullPage`, `KPullArea`, `KPullController`, `KBackSwipeHost`. `KPullArea` is for a handle the scroll view does not drive: a block pinned outside it, or a mouse drag (a scrolling page swallows those). `KPullPage(growsFrom: (place:, icon:))` makes the page grow out of a place on the screen, shaped as `KMorphSheet`'s page, instead of sliding up: the place is in the root navigator's coordinates and read once, at the push; a pull is refused until the page is full, leaving meanwhile takes the shape down off the screen, and from full on it is pulled and left like any other. It slides for a screen reader and jumps with animations off. `shrinksTo:` is asked at the pop: with a `(place:, icon:)` the page shrinks into it, from where a pull has left it; only over the first route, and neither for a screen reader nor with animations off; a window resized on the way ends it at once |
| A page over the whole app that pulls down into a round button and stays alive, or closes (not a route, not a sheet) | `KMorphSheet` around what stays behind, `KMorphTarget` around the button the page shrinks into (`icon` is what the page turns into on the way); the page's handle is a `KPullArea` fed by `KPullScope.maybeOf(context)?.start()`. The page is only clipped and moved, never resized; the sheet does not handle Back |
| Phone player page (flexible cover, lyric line or card, deck pinned or scrolled) | `NowPlayingScrollPage`; the gap, cover and deck row come from `nowPlayingLayout`; lyrics kinds `card`, `cover` (from `NowPlayingCoverBox.coverLyricsMinSide`), `under`, `title` |
| Player cover from the screen's top edge, fading into the page | `NowPlayingScrollPage(bleed: true)`, which provides `NowPlayingBleed` to `NowPlayingCoverBox` |
| A lower edge that fades into the page ground, over a picture or a scrolled block | `KGroundFade` (the ground's own colours, no mask or layer); `KStatusScrim` behind a status bar over a picture |
| Swipeable pages at a player page's bottom edge (no card) | `KBottomDeck`, one `KDeckPage` subclass per page, `KDeckLine` for a one line page. The deck draws the shown page's name with a chevron, standing still, and the dots; each half of the dots goes a page back or on. A page draws itself in its `KDeckRoom` (`size` includes the system bar inset `foot`; `line` says only one line fits; `moves` goes to `KGroundFade`). Height: `KBottomDeck.heightOf`, or a taller `row` from `tallRowHeights`. `KBottomDeck.pageShownOf` says whether that page is on screen; a page off screen has its tickers off. It spans the width it is given and adds its own side margins. A lyrics `action` word is always whole: its `text` is cut instead |
| Covers and plugin images | `KCover`, `KCoverMosaic`, `KImageTile` |
| Info/metadata blocks and overlays | `KInfoGroup`, `KInfoRow`, `showKOverlayPage` |
| Round control for one value (ring from min to max; drag up / right, with a finger only sideways so an up or down swipe scrolls the page, double tap to 0 or `onDoubleTap`, arrows, Page Up / Down, the wheel only while focused; `reachMin` / `reachMax` let the value go past the ring) | `KKnob` (`onChanged`, `onCommitted`, `onCanceled`) |
| A surface whose press must not scroll the page or move the sheet (press and hold, drag in any direction; within the touch slop it is a tap and reports no update, past it a drag counted from `onDragStart`; a double tap is two taps and counts on the second release; `sidewaysTouch` leaves a finger's up or down swipe to the page, `touchFrom` limits where a finger may start) | `KDragArea` |
| One press at a time across several drag surfaces, cancellable from outside | `KDragGroup` + `KDragGroupScope` |
| Ink target with the keyboard focus ring | `KFocusInkWell` |
| Forms, sliders, color pickers | `KTextFieldRow`, `KFieldRows`, `KPickerField`, `KErrorLine`, `KSlider`, `showKColorPicker`, `showKColorSourcePicker`, `KColorFieldPair`, `SetupValueRow.trailing` (a `KColorSwatch`) |
| Catalog stores (plugins, skins) | `KStoreSection`, `buildKStoreSectionSlivers`, `KStoreGrid`, `KStoreFilterBody`, `showKStoreFilter`, `KStoreRefreshingRow`, `KStoreEmpty`, `KStoreNoMatch`, `KCardSlice` (composed by `StoreFrame` in `lib/src/screens/store_frame/`) |
| Split live-preview page (Xem thử skin) | `KPreviewSplitLayout`, `KShrinkingCover` |
| Seek bar bent along a round cover edge | `KArcSeekBar` over `ArcGeometry` (which also clips the cover and places what is under it); flat styles only, rests as a faint line and comes out on a touch, a new song or play. On the phone player page it comes with `NowPlayingScrollPage(arc: NowPlayingArcParts(...))` |
| A turning record, and a record behind an album cover | `KRecord` under a `KRecordTurner` (one ticker; `turning` / `seen`; the floating player's cover reads its angle too), `KDiscCover`, `KDiscSteps` |
| The turntable of the phone player page | `NowPlayingScrollPage(turntable: NowPlayingTurntableParts(...))` over `nowPlayingTurntable` and `TurntableGeometry`; `KTurntableSlab`, `KTonearm` (the seek control) |
| Frozen seek bar preview snapshot | `KSeekFrozenTime` |
| Empty, notice, error, loading, toast | `KEmpty`, `KEmptyPage`, `KInlineNotice` (with a second button or a ×, the buttons sit in a row under the text at the end edge; over a list: `KStripOverList`), `KErrorAction`, `KHintCard`, `KStreamingDots`, `KSkeletonLine`, `showAppSnackBar` (`persistent` stays with a ✕; `showAppSnackBarOn` also takes a second action, the two then on their own row under the message; Esc closes it on desktop; only the first tap counts and a message too tall for the window scrolls), `showCountdownSnackBar` |
| A small pill that floats over every page: a round cover and 48 dp buttons, dragged to either edge, tucked half past it when left alone | `KFloatingPill` (`tint` puts the cover gradient on its surface, as on any `KFloatingBlock`; laid over the area of its scope; the caller remembers `side` and `height`, a share 0 to 1; `KFloatingPillController` tucks and wakes it; `hidden`, it follows the floors but keeps the last one where there is none, until woken); a page says how low it may stand by wrapping its bottom block in `KFloatingFloor` (snack bars of `showAppSnackBar*` / `showCountdownSnackBar` already do), under one `KFloatingFloorScope`; a thing over the page that is not a route wraps itself in `KFloatingCover(active:)` (`KFabMenu` and `KSuggestionAnchor` already do) |
| Icon, text and buttons on one line, the buttons below when the text gets narrow | `KMinTextRow` |
| A card floating over the end of a body, above a bottom bar, its height the body's bottom padding | `KFloatingOverBody` |
| Something above a field that gives way when the field grows in a short window | `KYieldingHead` |
| A widget that takes a smaller form when the height offered is too small | `KAreaBuilder` (decide from the height offered and tokens, never from the widget's own size) |
| One line cut at its start (a host: the end names the site) | `KTailText` |
| One line of a name and a detail: the name is cut first | `KKeptDetailLine` |
| Work in progress: a ring, a bar | `KSpinner` (never a raw `CircularProgressIndicator`), `KProgressBar` (`thickness`); both stand still with animations off |
| Copy to the clipboard | `copyText` (says when the system refuses) |
| Main button of a dialog or form footer, with its working state | `KMainButton`, `KDestructiveButton(busy:)`, `KBusyLabel` |
| Ruby / phonetic annotations over text | `KRubyText`, `KRubySpan`; `trailing` draws a span of its own style right after the text |
| Timed sweep over a text (sung part full, the rest dimmed) | `KTextSweep` around the `Text` / `KRubyText` already there, `KSweepSpan`; a `null` `position` draws it as it is; at `unsung: 0` (hidden until reached) the dimming comes at once, with no fade, and a span with `start == end` lights at once; `caret` (`KSweepCaret`) stands after the last span reached, after the last one without a `position`; `behind` paints a bar behind each row of the text, under the dimming and whatever the spans cover (`behindSwept` dims it with the text, `behindTail` leaves the last characters bare); `mark` (`KSweepMark`) tells the word being sung apart: its own colour (emoji keep theirs; it fills the height of the row, for marks that stand out of their box), a pill or a bar behind it, its own dimmed opacity. The pill and bar are sized by the deepest first span of the text, not by its root. `KTextSweep.placeOf(root, span, pill:)` tells where something can stand on a word of the first sweep below `root`, also on text never swept: a span without a box of its own (marks alone) gives the one before it |
| Sizes of a lyrics area by its surface and width (never read a width in `lib/src/`) | `KLyricsMetricsBuilder`, `KLyricsMetrics` |
| A column that shows only whole rows within a height (a card too small for its lines) | `KWholeRows(limit:, shift:)`; the first row is cut at the parent's height, `shift` scrolls it |
| Colours that must read on a cover-tinted page ground | `KGroundAccent` (the accent), `KGroundColors` (any set of colours, from the painted grounds) |
| Section help icon | `KHelpIcon` (`KIcons.help`) |

Optional slots for a widget that may draw at zero size: `KMediaCard.line3Leading`
(a mark before the third line, followed by " · " only when it has a width; never
tappable or focusable; on a plain row its icon is `primary` and an error is
`error`, on a row `KMediaRowHighlight.of` reports as current or selected both
take the row's text colour) and `KDetailHero.status` (a line above the description
that keeps room only when it has a height).
`KMediaCard.line3Strong` (`KGridCard.detailStrong` on a grid card) draws the
third line bold in the title ink: why the current song stopped, on a row that is
not dimmed. `KTimeRow.detailsColor` colours the middle text alone.

`KFastScroller` is used on long library lists and detail pages (Songs, Albums,
Artists, Genres, Folders, and detail views); short or chronological views
(Languages, Playlists, History, Queue, Search, Online) intentionally omit it.

## Buttons

The theme gives every button its height (40 on the phone, 32 on desktop,
`KButtonMetrics`); a call site sets no `minimumSize` for that.

| Job | Use |
|---|---|
| Main action of a page, form or detail header | `FilledButton`, words, an icon in front allowed |
| Main button of a dialog or form footer | `KMainButton`; `KModalButton` in a modal footer built from `KModalButton`s |
| Delete | `KDestructiveButton`; `KModalButton(emphasis: KModalEmphasis.destructive)` next to other `KModalButton`s |
| Try again after an error | `KErrorAction` |
| A button whose action is running | `KBusyLabel` (or `busy:` of the button above) |
| On / off | `KSwitch`, `KToggleIconButton`, `KTonalToggleButton` |
| A link in text | `KTextLink` |
| Icon only | `KIconButton`; when an icon may stand alone: the table in `.claude/rules/ui.md` |

## Big text (from 150 %)

`isBigText(scaler)` / `kBigTextScale` (`hilody_ui`) is the one threshold; below it nothing changes. From it: the Playlists hub is one column; `KListSortFilterBar` moves its right group to a second line when both do not fit (sticky bars pass `KStickyBarSliver(grow: true)`, and `target:` so a fast-scroll jump uses the measured height); `KGridCard` shelves and grids are 1.25 times as wide with two title lines; page header titles stop growing (`pageTitleScaler`); `kCountedDecoration` / `KTextFieldRow` show a whole field error with the counter under it. `isLargeText` stays the separate 200 % rule. A dimmed `KFabMenu` pill keeps a solid ground at every scale.

## Now playing in media lists and grids

`KMediaCard` and `KMiniMediaRow` keep their ordinary background, secondary
lines and icons. A 4 dp `primary` stripe sits flush with the leading edge,
10 dp from the top and bottom, with 4 dp inner corners. On filled `KGridCard`
tiles the stripe spans just the text block. It mirrors in RTL and takes no
layout space. The title uses `primary`. If a cover tint drops contrast
below 4.5:1 against the row, adjust the primary tone for the title alone.
Selection keeps its own fill and text colours while the stripe remains.
Cover playback marks and screen reader announcements are independent.

## Selection rows and pickers

Never use radio buttons. Choose the control by what the user picks:

| Values | Control |
|---|---|
| Text-only options | **Text row** (`SelectionRow` without `leading`) |
| Options with icon, logo, or cover | **Icon row** (`SelectionRow` with `leading`) or **Media row** (`SelectionRow.media`) |
| 2-4 short values, always visible, single choice | **Segmented button** (`KSegmented` / `KSegmentedOutlined`): tonal fill on chosen segment, no check mark |
| Many wrapping short values (filters) | **Chips** (`KChip`): `secondaryContainer` tint on chosen chip, no check mark |
| Visual options (color, cover, layout, seek style) | **Preview cards** (`showPreviewCardPicker` / `KSeekStyleCard`) in a grid: 2 px `primary` border + small check badge in corner; in a `KPreviewStrip` and its grid the `KCheckMark` sits under the card instead |
| Multi-select of songs or items in a list | Cover mark (`KCheckMark` cover style): disc + tick on selected cover, ring on unselected covers in selection mode |
| Independent fallback/default flag on preview cards | **Fallback mark** (below) |

### Text rows vs icon rows

- **Text row (no icon):** `KCheckMark` at the start (faint ring when unselected,
  `primary` disc + tick when selected), selected row gets tinted background and
  bold title. Same for single and multi choice.
- **Icon row (icon/logo + text):** icon on the left, selected row gets clearly
  visible tinted background and bold title as the main signal.
  - Single choice: no check mark by default; add a plain `primary` tick on the
    right only when tint alone is insufficient.
  - Multi choice: always show a plain tick on the right of chosen rows and
    reserve an empty slot of the same width on unchosen rows so titles never
    shift.
- Subtitles under values are allowed; disabled rows are dimmed rather than
  silently hidden. A disabled two-line row never puts one opacity over both
  lines: text uses `KRowColors.disabledTitle` (≥ 4.5 : 1) and
  `disabledSubtitle` (≥ 3 : 1), so line 2 stays quieter than line 1; pictures,
  badges and marks fade to 0.5 on their own. Marks animate and turn instant when animations are disabled.
- Confirmations before changing a choice go through the `confirm:` callback of
  `showSelectionPicker` so cancelling keeps the picker open (never pop then ask).

Seek bar ★: besides Lượn, Thanh phẳng and the skins built on them, scene skins
(`track.kind: scene`) are eligible, since their pictures need no waveform.

### User rules for selection rows (word for word from the workspace rules; pointers to workspace files kept as written)

> ## Fallback mark ★ (user 2026-11-25, changed 2026-12-03: passive mark, set elsewhere)
>
> - A second, independent flag: which eligible value stands in when the chosen one cannot be used (Thanh tua: the style shown while a song has no waveform; eligible = styles that need no waveform: Lượn, Thanh phẳng, skins built on them).
> - **On preview cards it is only a mark:** a small Fluent `star` (filled, `primary`) before the name on the title line of the one card that has it. Not a button, no outline stars on other cards, nothing to tap on the card. Never over the preview picture.
> - **Set it elsewhere:** a row "Dùng ★ {value} ›" under the card grid opens a single-choice picker of the eligible values (icon rows: tinted background, no ✓).
> - **Exactly one** value has ★ (a default is set, e.g. Thanh phẳng). Moving ★ **never changes the chosen card** (and choosing a card never moves ★).
> - Widget: `KSeekStyleCard` in `hilody_ui` takes intent (`fallback: true`), never the icon; spec `mockups/screens/00-seekbar-styles.md` › Bản 15, catalogue `00-seekbar-controls.md`.

> - **Rows with a cover (user 2026-11-19):** in every picker, sheet and dialog, an option that shows a cover (song, album, artist, playlist, image) uses the **same row as the library lists** (the `KMediaCard` row of `SongTile` / `AlbumTile`: height, cover size, radius, text styles, padding) and the **same gap between rows** as those lists, with the selection state on top. Never a separate smaller cover row. Only text rows and plain-icon rows use the compact `SelectionRow` sizes.
> - **Tint shape vs edge (user 2026-11-19):** a selected / hovered / pressed row tint is either **full width with square corners** (it touches the container's left and right edges) or **rounded with an inset** (a gap of at least `KSpace.x2` to both edges of the sheet, dialog or panel). Never a rounded tint that touches an edge. Mobile bottom sheets use full width, square corners (rows stay flat full-width on mobile); desktop dialogs and anchored panels use rounded + inset. `SelectionRow` / the sheet and panel in `hilody_ui` decide it, never a call site.
> - **Overflow menu exception (20/12/2026).** Only ⋮ menus (including long-press, right-click and all their sub-pages) group rows in cards with 16 dp corners, 12 dp side margins and 8 dp gaps. On mobile the square tint spans the card, which clips its corners. On desktop the rounded tint stays 8 dp inside the card. Other sheets and dialogs retain the rule above.
> - Multi-choice sheets (`showMultiSelectionPicker`) with two or more enabled options start with a tristate "Chọn tất cả" row and the count `n / N` as subtitle (exception, user 2026-11-17: the "Thêm vào playlist" picker has none); its mark follows the rows' kind (text rows: `KCheckMark` ring / dash / tick at the start; icon rows: plain ✓ / dash / nothing on the right).

> Applies to all new UI. On mobile the same rows are used inside sheets; touch targets of the rows stay at least 48 dp tall. Exception (user 2026-11-17): dropdown item rows (compact menus anchored to a trigger, e.g. the sort dropdown, the template for every dropdown) are 40 dp tall on both shells with a 36 dp visible shape (tint, hover, pressed, focus) centred and 2 dp transparent above and below; everything else stays at least 48 dp on mobile. **Every dropdown uses the sort dropdown's size** (user 2026-11-19): a desktop anchored panel (anchored `SelectionPicker`, sort dropdown, any future dropdown) has 40 dp rows (36 dp visible tint), row text `bodyMedium`, subtitle `bodySmall`, title (if any) `titleSmall`, caption `bodySmall`, list padding 8 with no gap between rows, width following the content (sort: 160–280; pickers with subtitles: 200–360). Text rows keep their `KCheckMark` at the start, at the dense size. Bottom sheets on mobile keep the normal 48 dp rows and `bodyLarge`. One place decides it (`SelectionRow` dense + the panel in `hilody_ui`), never a call site. This 48 dp applies to the row, not to icon buttons inside it: those are `KIconButton` (tap area = icon + padding, see `04-ui-rules.md` §3.6 and §8).

## Hints and help icons (`KHelpIcon`)

Use `KHelpIcon` (`packages/hilody_ui/lib/src/widgets/k_help_icon.dart`, renders
`KIcons.help` inside a `KIconButton`) for section-level help hints. Short
messages (up to `KHelpIcon.longMessageLength`, 140 chars) open an anchored
popover; longer messages open a bottom sheet on mobile or an anchored panel on
desktop. Desktop opens on hover, click, or focus + Enter; mobile opens on tap.

> **Hover state of a custom widget:** use a `MouseRegion`, not `onShowHoverHighlight` of `FocusableActionDetector`. A dialog opened with the mouse hides focus highlights (`ModalFocusPolicy`), and that callback then stays silent.

Esc, Back, or tapping outside closes it. No setting hides help icons, and screen
readers expose the hint as the section's accessible description.

### User rules for hints (word for word from the workspace rules; pointers to workspace files kept as written)

> ## Rule (user 2026-11-18, changed 2026-12-25)
>
> - **ⓘ may also be used outside Cài đặt, but the user is told each time (user 2026-12-25, replaces "ⓘ only inside Cài đặt"):** whoever adds an ⓘ outside `/settings` names the place and its text to the user. In use there: the *Dịch vụ dịch* page of the Dịch lời modal (07), and "Chỉnh nhanh" on the Bộ cân bằng page.
> - **Only after a section title** (h2 / h3 level, `SetupSection` title). **Pickers and sheets have no ⓘ** (user 2026-11-18): their explanation is a visible caption under the picker title, and the row that opens the picker does not repeat it as a desc. Dialogs: a needed sentence is the dialog body. Never on a row, a menu item, a field label, next to a lone button, on the page title (`PageHeader`) or on a section without a title.
> - **ⓘ holds only a note about the whole section** (it applies to every item under it, e.g. Thư mục nhạc "Hilody scans these folders and every subfolder", Loại trừ, Tab trong Thư viện). **A sentence about one row is that row's visible desc line** (`bodySmall` `onSurfaceVariant` under the row title, before its state line), never merged into the section ⓘ and never an ⓘ of its own. A section whose only explanations are per-row sentences has no ⓘ. A self-explanatory row has no sentence.
> - **Outside Cài đặt**: a sentence the user really needs to use the thing right (unexpected behaviour, data sent somewhere, syntax they must know) is **one line of visible text** (dialog body, a line under a group title, M3 supporting text) or an ⓘ after the section title. Everything else is left out of the app; long how-tos belong on the future help website (todo `DOC-01`; no links in the app until it exists). Never go back to one explanation line under every row.
> - **Help icon:** Fluent `question_circle`, `KIconSize.xs`/`sm`, `onSurfaceVariant`, at the end of the heading; a `KIconButton` (tap area = icon + padding).
> - **Opening:** desktop on hover, click or keyboard focus (Tab + Enter); mobile on tap. Short text opens a small popover anchored to the icon; long text opens a bottom sheet (mobile) / anchored panel (desktop). Esc, Back or a tap outside closes it.
> - **No setting hides the icons** (the "Hiện biểu tượng chú thích" switch was removed 2026-11-18).
> - **Screen readers:** the explanation is the accessible description of its section (or picker / dialog).

### Always visible as text (never hidden behind a help icon)

- Row state or current value (e.g. lyrics status, active source count, saved state).
- Warnings and consequences of an action, especially data loss (confirmation
  dialog bodies, non-destructive notices).
- The plugin install screen's sentence that the plugin chooses where it sends
  data, and the host list on the plugin detail page.
- Errors, empty states, and progress indicators.
- Input helper text (M3 supporting text, replaced in place by validation errors).
