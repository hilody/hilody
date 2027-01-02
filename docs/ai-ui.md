# AI chat UI and settings

Read when modifying the AI chat panel/page, `ChatHost` shell integration,
view-state lifecycle, markdown answer rendering, composer/pickers, action cards,
"Ask AI" entry points, Settings › AI chat, or the prompt template editor. Covers
`lib/src/ai/ui/`, `lib/src/ai/state/chat_view/`,
`lib/src/shell/ui/{chat_host_shell,ask_ai_entry_shell}.dart`, and
`lib/src/screens/settings/{state/ai_prompt_*,ui/ai/}`. Engine internals live in
[ai.md](ai.md); shell/layout rules in
[shell-and-navigation.md](shell-and-navigation.md).

## Surfaces, `ChatHost`, and breakpoint hand-over

- **One chat, two surfaces:** `ChatSurface` (`lib/src/ai/ui/chat_surface.dart`)
  renders the active conversation or history view in both places:
  - **Desktop (`FormFactor.desktop`, width >= `KBreakpoints.desktop` = 1200):**
    inside the shell's right panel (`RightPanelKind.chat`).
  - **Mobile (`FormFactor.mobile`, width < `KBreakpoints.desktop`):** inside
    `ChatPageMobile` on the root navigator at `/chat` (`KPullPage`, registered
    by `AiExtension`). `openChatPage` pushes `/chat` at most once (a second Ask
    never stacks a second page). Pages, sheets and dialogs over the chat are
    popped first (the queue sheet, which go_router does not list), stopping if
    one refuses or the chat page leaves the stack.
    `openChatPage(router, from:)` passes the rectangle to grow out of as the
    route's `extra` (left, top, width, height), which `AiExtension` turns into
    `KPullPage.growsFrom`; without it the page slides up. A page already in the
    stack does neither.
- **`ChatHost` seam (`lib/src/ai/ui/chat_host.dart`, `lib/src/shell/ui/chat_host_shell.dart`):**
  `ai/ui/` never imports `shell/` or `router/`. `lib/hilody.dart` overrides
  `chatHostProvider` with `ChatHostShell`:
  - `isPanel`: reads `rightPanelProvider == RightPanelKind.chat` (the shell
    decides, never the route stack, so a route pushed above `/chat` cannot
    accidentally close a closed panel).
  - `buttonIcon`: the chat's mark in the round button, worn by a page growing
    out of it.
  - `placeToShrinkInto()`: where `/chat` shrinks into as it is popped, asked
    at the pop; null on desktop, with nothing to keep, or under the player
    panel, and the page slides down.
  - `close()`: closes the right panel on desktop, or pops `/chat` (fallback
    `router.go('/')`) on mobile, where the chat then waits in the round button.
  - `openQueue()`: switches desktop right panel to `RightPanelKind.queue`, or
    opens `showChatQueueSheet` on mobile.
  - `openSettings(location)`: on desktop, `router.go(location)` beside the
    panel. On mobile, routes outside the shell push over `/chat`; shell-branch
    Settings routes cannot push over `/chat`, so `ChatHostShell` records a
    `ChatReturn` in `chatReturnProvider` (capturing `openedPath`, the page under
    `/chat`, and whether Now Playing was open), closes Now Playing, navigates
    with `router.go`, and clears `chatReturnProvider` once the user leaves that
    Settings page. Non-Settings shell routes (e.g., opening a created playlist)
    clear `chatReturnProvider` and follow normal tab Back rules.
- **Leaving the phone's chat (`lib/src/shell/ui/chat_place_sync.dart`):** when
  `/chat` leaves the router's stack, whoever asked (⌄, a pull on a header,
  Back, "Go to", a link, the pill, `go`), the chat waits in the shell's round
  button, as long as there is something to come back to: a message, a draft that
  holds words of the user's (the skill's "/name" alone does not count) or a
  running turn. The conversation, draft, mention names and history view are kept (not the history view where the chat leaves
  through `leaveRootPages` or `popRootUntil`: the first Back closes it there).
  It is taken once the page is gone. Nothing
  waits there after:
  - Back with no answer running (`closeIdleChat`; a rename or the history takes
    Back first),
  - `openSettings` while `ChatReturn` lives, as Back there shows the chat (it
    does wait there once the return is dropped),
  - a window turned desktop (the open chat moves to the panel, a waiting one is
    dropped),
  - ✕ or a swipe on its card, "Đóng tất cả", or deleting everything there was
    to come back to. The answer goes on and the chat stays in the history.
  A "Go to" from a song in an answer first leaves the chat (`leaveRootPages`)
  and closes the player panel it may have been opened over.
  While it waits there, its entry says what the turn is doing
  (`minimisedChatProvider`): answering, needs your OK, and, only for a turn
  that ran after the page started to leave and was not stopped, answered or
  failed until the chat is opened (failed also when it ends on another card:
  timed out, plugin updated or removed). A permission that expired may stay red
  until then, and an answer that ends while `ChatReturn` lives marks nothing.
- **Breakpoint hand-over (`AppShell._syncChatPlace` in `lib/src/shell/ui/app_shell.dart`):**
  When crossing `KBreakpoints.desktop` (`1200`), the shell moves an open chat
  between the right panel and `/chat` automatically without losing session or
  draft state. A window starting narrow with the panel saved open on chat just
  closes the panel (the phone never opens chat by itself).
- **Play context label:** `AiPlayContextLabelSync`
  (`lib/src/ai/ui/play_context_label_sync.dart`) wraps the shell body in
  `AppShell` and syncs the localized queue-source label into
  `aiPlayContextLabelProvider` post-frame.

## View state that outlives widgets (`lib/src/ai/state/chat_view/`)

Breakpoint swaps unmount one surface and mount the other (no `GlobalKey`
reparenting across the swap). Persistent UI state lives in keep-alive providers
so swaps are seamless:

- `chatMessagesHoldProvider` (`chat_view_state.dart`): watched by `ChatSurface`
  so the active conversation's message list stays alive across panel/page swaps.
- `ComposerDraft` (`composer_draft.dart`): stores `TextEditingValue` with
  `composing: TextRange.empty` (IME composing range is widget-local; comparing
  without it in `composer_draft_binding.dart` avoids cancelling active IME
  composition).
- `composerSendNoticeProvider` (`composer_view.dart`): holds the active
  refused-send notice (`NoticeMissingData`, `NoticeOversize`,
  `NoticeSendFailed`) across swaps.
- History grouping (`history_view.dart`) groups by local calendar day (not
  rolling 24-hour windows).

## Answer renderer, composer, and cards

- **Streaming markdown (`assistant_blocks.dart`, `chat_markdown.dart`, `lib/src/ai/ui/markdown/`):**
  - `AssistantBlocks` feeds deltas incrementally into `ChatMarkdownStream`.
    Closed blocks are parsed once and batched into immutable `_BlockGroup`
    widgets of 40 blocks each, keyed by block index via `GlobalKey` so a closing
    track box retains its scroll position when moving out of the open tail.
    Streaming deltas only re-parse and rebuild the open tail.
  - **Tables (`ChatTable`):** a line with `|`, its `|---|` rule with as many
    cells, and the rows under it. Anything else with a `|` stays text. Cells
    wrap between words; a table whose words do not fit scrolls sideways. A copied
    answer has one line per row, cells set apart by tabs.
  - **A finished answer is several rows of the message list** (`answerParts`):
    one per block, one per item of a list block, and a last one for "stopped"
    and the footer; only the rows near the screen are built. An answer that
    streamed while the list was on screen stays one row until the chat is opened
    again. A song box of a split answer keeps its scroll position through page
    storage (the row's key).
  - **A chat opened on a long last turn** (more than 24 rows) puts the list's
    centre on the last answer's end, so a tool card of that turn opens upwards.
  - **`[[t:ID]]` known-tracks gate (`track_row.dart`):** `ChatKnownTracks`
    provides the `Set<int>` of track IDs actually seen in the conversation
    (tool results from `songRowIdColumn`, `DonePart` changes, context chips).
    `ChatTrackRow` renders a tappable song row only when `ID` is in
    `ChatKnownTracks` and exists; unknown or fabricated IDs render as literal
    `[[t:ID]]` text. Consecutive song rows render inside a capped `KCappedList`
    (`chatListMaxRows = 8`).
- **Composer lock table & IME (`composer_view.dart`, `composer_field.dart`, `composer_text_controller.dart`):**
  - **While streaming or running tools:** button switches to `ComposerAction.stop`;
    the options button and prompt chips lock, and the rows of an open options
    panel dim; text field stays editable so the user can draft the next message.
  - **While a confirmation card is `pending`:** all controls stay enabled;
    sending a new message denies the pending card.
  - **Plugin removed / reinstalled:** field locks (`editable = false`) and shows
    the `NoticeRemoved` / `NoticeReinstalled` card. The options button then reads
    "Choose an AI service" and the panel's Model row is dimmed; the service and
    permission rows stay usable. A chat made before any chat plugin was
    installed is not this case: `ChatSessionController` binds it to the first
    one to appear, with no switch line.
  - **Chat options (`composer_buttons.dart`, `options_panel.dart`):** one
    button (service icon, model, ⚡ for automatic permission only; its label
    says service, model and permission) opens "Options for this chat"
    (`showPickerFrame`: sheet on the phone, panel on desktop). The service and
    model rows open `showPluginPicker` / `showModelPicker` on top of it; the
    permission is chosen in place, automatic after `chatAutoModeConfirmProvider`.
    "Add an AI service…" closes the panel before the store opens. A model
    request from outside (`modelPickerRequestProvider`, the error card) is
    taken by the message box and opens the model picker directly, as the
    card's button does.
  - **Sending prerequisites:** requires a ready plugin (key/model/required
    config), words of the user's in the field (`composerBlankProvider`) and no
    mention whose tool group is off (`NoticeStruckChip`). A model without
    tools has no card: the model picker shows the tag.
  - **Notice card (`chat_notice_card.dart`):** the one card for every reason
    (`ComposerNotice`: readiness, then a struck mention, then a refused send). It
    floats over the end of the chat, right above the composer:
    `ChatSurface` lays it out as a third slot without taking height from the
    body, and hands the body the card's height as `MediaQuery` bottom padding
    (same frame), which the message list, its jump button and the empty
    greeting keep clear. One button at most (short label, the object in the
    screen-reader name); it goes under the text when there is too little room.
    A × only on a refused send, and a sideways swipe on such a card does the
    same (`KSwipeActions.remove`: a quarter of the width or a fling). A refused
    send's card also ends when the user's words change, never when only the app
    writes or rewrites the skill's "/name". "Send again" and the short version ask the
    composer through `composerSendRequestProvider`. The prompt chips hide while
    a card shows. A skill's card reads the same as the field's: the
    "/name" painted as a warning says which, and deleting it takes the skill off.
  - **IME & keyboard:** `isComposing(value)` checks valid non-collapsed
    composing range. While composing, Enter and `{{` belong to the IME (never
    submitting or opening the variable autocomplete list) and
    `ComposerTextController` preserves the IME underline inside painted
    `{{variable}}` spans. Desktop: Enter sends, Shift+Enter inserts newline.
    Mobile: Enter inserts newline (send button submits).
  - **`{{` list:** `VariableList` (a `KSuggestionList`) floats above the whole
    message box through `KSuggestionAnchor`, in the `Overlay` that
    `ChatSurface` puts around its body and composer. It takes no focus; a tap
    outside closes it and still lands; Esc closes only the list (`KEscClaim`).
    Desktop tints the first row, mobile none until an arrow key.
  - **Mentions and the "@" list (`mention_list.dart`,
    `whole_mention_delete.dart`):** "@" at the start of the field or after a
    space, bracket or quote lists what is offered (the playing song, the open
    page, the selected songs), filtered by name or second line; no match closes
    it, and a bare "@" with nothing to offer says how to get something. It stays
    shut inside or right after a mention and while a turn runs. Choosing writes
    the name and a space. A backspace at the end of a mention, or of the
    skill's "/name", deletes all of it, and so does a longer deletion that
    starts behind it. Both are painted alike, and as a
    warning when they cannot be sent. See [ai.md](ai.md) for what is sent.
  - **Skills in the composer (`skill_slash.dart`):** the chosen skill is the
    "/name" the field starts with, followed by a space or nothing
    (`skillHeadLength`); `composerSkillTokenProvider` holds the one the draft
    was given, so it can be taken back after the chat left the screen.
    - The choice writes the text: opening a chat, a rename, a skill deleted or
      switched off rewrites or removes the leading "/name" and keeps the rest
      (`ComposerDraft.seatSkill`). While the skill is loading or cannot be read
      the text is left alone.
    - An edit chooses: deleting the name takes the skill off; undo, a paste or
      typing a whole name chooses it again, without writing it twice
      (`skillAtStart`: the chosen one, or the one a "/" in front just took
      off, while it still leads, else the longest name). The field is followed only once it shows the open chat's skill, so
      a key right after a switch changes nothing.
    - The words without the name are what is sent, titled and checked for
      mentions; a saved prompt goes between the name and the words. After a
      send the field keeps the "/name " and counts as empty.
    - A "/" at the start of the field opens the list while the caret is at the
      end of that "/word", whatever follows it (`slashQuery`), but not inside
      or right behind the chosen "/name", where Enter sends; unlike `{{` the
      composing text counts, and while a "/word" is at the caret there is no
      "@" or `{{` list. With a draft after it the "/word" is painted like a
      variable. Choosing replaces the "/word" (and another skill's name right
      after it) with the skill's, the caret behind it. The list has the user's
      and the installed repository skills (`chatSkillsProvider`) that are
      switched on (`showInSlash`), by name or name slug, then description; a
      repository skill whose name another has leads its second line with the
      author (`skillAuthorLines`); a skill with a bad variable is dimmed
      (`brokenSkillIdsProvider`, once per catalogue). Desktop chooses with
      Enter / Tab, the phone by tap; while the list has rows Enter never sends,
      nor does a held Enter. The marked row is kept by skill id. Under the rows
      are "find in the store" and "manage skills". The list is closed while a
      turn runs; deleting the name is not locked.
    - A skill switched off does not go with a message, like a deleted one
      (`activeSkill`). Field and card read `composerSkillProvider` (an
      `AsyncValue`: loading and error are not "no skill"), which never holds
      another chat's skill. While it loads, Send, Enter and the prompt chips do
      nothing.
  - **Skill cards:** a refused send that the skill caused (missing variable,
    too long a value, the whole block over the model's window) leaves a notice
    carrying conversation and skill (`SkillOwner`). It goes with that skill,
    the loaded song, a tool group switched on or an edit of the user's words; a late
    result for another skill or chat shows none, nor does a skill too large for
    another model than the chosen one. The size notices (the field's too) also
    go with another model or plugin. The listeners write after the frame: a
    paused one fires while the returning chat builds. A skill's missing
    variable does not mark the field.
  - **Folding (`composer_fold.dart`, phone shell only):** `composerFolded`
    makes the box one line (the field and Send / Stop) when the field has no
    focus and no words of the user's (the skill's "/name" alone is none) and no
    sheet or picker is opened from the box. The button row and the small prompt
    chips are gone while folded; a notice card does not keep it open. The field
    keeps one place in the tree (keys on what comes and goes), so both forms
    are the same `TextField` state. Only a change of form animates (`FoldSize`
    inside the background and around the prompt chips, `KMotion.press`, bottom
    edge still, off with animations disabled).
  - **Leaving the field (phone shell):** a tap or click outside the box (not a
    drag, and on the lift so the tap still lands), or, with nothing written, a
    keyboard that closes (Android's Back; read from the `View`) or a successful
    send, or a drag of the messages (the list's own scroll listener, not
    `keyboardDismissBehavior`, whose switch rebuilds the scrollable at 0; with
    text in the field the drag keeps the keyboard). The box and the notice card are
    `TextFieldTapRegion`s, so their buttons are inside.
  - **Caret handle (`caret_handle.dart`, Android):** Flutter hides the caret's
    handle by opacity only, and it hangs over Send when the text ends above it;
    a hidden one lets the taps through.
  - **Short windows:** `ChatSurface` bounds the composer by the chat's height;
    the field scrolls, the buttons stay. Offered less than the open box needs
    for one line of text at the current text size (`KAreaBuilder`), the composer
    takes the folded one-line form on both shells, with the field and Send /
    Stop live, no animation; the prompt chips step aside and return with the
    room. They also step aside when the box and their row do not both fit.
    After a refused send the keyboard closes when the notice card, laid out
    over it, is cut short (its scroll view has something left to scroll), in
    either form of the box; a card that fits, or a busy send, keeps it.
  - **Scroll on send:** a user message newer than the last row shown takes the
    message list to the end, following again (an older page adds nothing
    after that row).
  - **On messages:** the bubble starts with the skill's "/name", painted like
    a mention (copy leaves it out); only chips no word names show under it. The
    answer's footer "time · model · / name", wrapping onto more lines, the dot
    after a part; its time opens by tap or focus, not by hover. A turn that starts above the
    loaded window takes its name from `latestUserSkillProvider`.
- **Cards (`lib/src/ai/ui/cards/`):**
  - `ConfirmCard`, `DoneCard`, `ErrorCard`, `LimitCard`, `SkippedCard`,
    `UnknownResultCard`, `TurnNoticeCard`. `SkippedCard` derives its
    reason/refusal via `skipFromResultText` (`skipped_card.dart`) and
    distinguishes prior-action interruption from D5/D6 app-close interruption.
  - **"Đã dừng" with [Thử lại]:** a stopped answer offers `retry()` while it
    is the newest turn row, has no `ErrorPart` (then the error card does) and
    the turn is idle. `chatItemsOf` leaves out a plain stopped answer once a
    later assistant row of the same turn exists (view only).
  - `TurnNoticeCard` (`ChatTurnNoticeItem`, derived by `turnNoticeOf` /
    `chatTurnNoticeProvider` outside `stored_error_card.dart`) appends a
    trailing `[Thử lại]` notice on the newest non-flattened tool round for
    app-close interruption, mid-batch save failure, or a failed Stop (without
    changing `turnEdgesOf` or existing card keys). `ErrorCard` and
    `TurnNoticeCard` both reset `_retrying` by awaiting `DriverStarted.done` in
    `try/finally`.
  - `UnknownResultCard` picks wording by cause (timeout, live interruption, or
    app close), `ToolCard` drops its spinner and delegates to
    `UnknownResultCard` for a `running` row when `turnState != runningTools`,
    and `ConfirmCard` renders halted/Auto-mode `allowed` rows as skipped while
    disabling Allow / Deny while `chatCardSettlementPendingProvider` (Stop debt
    or restart recovery) is true.
  - Only cards of the latest turn are live (buttons, countdown, retry,
    `replayQueue`); older cards render read-only (event rows such as
    plugin/model switches do not start a newer turn, and an earlier `ErrorCard`
    becomes read-only once retried). `LimitCard` never retries.
  - `TrackRowsPreview` (`track_rows_preview.dart`) renders compact non-tappable
    song snapshots (all rows up to 6, else 5 + expand button; capped scroll box
    above 8) and fetches `TrackInfo` in batches via `trackRowLoaderProvider`
    with zero per-row live DB watches.

## "Ask AI" entry points and page suggestions

- **Entry seam (`lib/src/library/ui/menus/ask_ai_entry.dart`, `lib/src/shell/ui/ask_ai_entry_shell.dart`):**
  Wired in `lib/hilody.dart` (`askAiEntryOverride`). Menus and detail screens
  call `AskAiEntry` with a `ChipPart`: its mention is written into the draft
  and the chat surface opens (desktop right panel or mobile `/chat`), without
  `library/` importing `ai/`.
- **Page suggestions (`page_suggestions.dart`, `chat_suggestions_sync.dart`):**
  Supplies what the "@" list offers: the playing song, the selected songs and
  the page the chat was opened over.

## A build without a chat engine

`chatCoreProvider` is the one switch: null means no chat engine. There is no
build flag. Every way into the chat is left out, with no dimmed row and no
message in its place:

- `askAiEntryOverride` gives no entry, so Now Playing has no button and the
  menus have no "Ask AI" row (`askAiRow` returns null).
- No chat button in either shell; Ctrl+J and Ctrl+Shift+O are not handled.
- A right panel saved on the chat shows closed and the saved value stays.
- `/chat` leads to `/`; `/settings/ai` and every page below it lead to
  `/settings`, which has no AI row.
- `chatPluginsUsableProvider` (`plugins/state`, which cannot see the engine) is
  false: the store has no chat kind chip and lists a chat plugin only once
  installed, plugin and install screens have no "Ask AI" row, and a repository
  of skills alone is not suggested. A chat plugin can still be installed from a
  file or link, set up and removed; an added skill repository can be removed.
- `webPluginsUsableProvider` works the same way for web search plugins, but is
  false whenever `aiToolRegistryProvider` has no `web_search` tool, with or
  without an engine: no web search chip and no web plugin that is not installed.
- No session command writes (they throw, `send` fails), so stored chats and
  skills stay as they are.

AI translation of lyrics is a plugin kind of its own and is not affected.

## Settings › AI chat and prompt editor

Owned by `lib/src/screens/settings/ui/ai/` and
`lib/src/screens/settings/state/ai_prompt_*.dart`. Every control applies and
saves immediately.

- **Routes & link seam:**
  - `lib/src/ai/ui/ai_settings_link.dart` declares `aiSettingsLocation`
    (`'/settings/ai'`), `aiSettingsToolsLocation` (`'/settings/ai/tools'`) and
    `aiPluginStoreLocation` (`'/settings/plugins?kind=aiChat'`) so `ai/ui/`
    never imports `SettingsPaths`.
  - `SettingsPaths` (`lib/src/screens/settings/settings_routes.dart`) adds
    `aiSkills` (`'/settings/ai/skills'`, declared as
    `aiSettingsSkillsLocation` beside the two above), `aiSkillNew`,
    `aiSkill(id)`, `aiSkillCopy(id)` (`'.../skills/new?copy=$id'`),
    `aiTools`, `aiPrompts` (`'/settings/ai/prompts'`), `aiPromptNew`
    (`'.../prompts/new'`) and `aiPrompt(index)` (`'.../prompts/$index'`). Each
    is nested under its parent, so a deep link has the parents under it.
  - The composer notices about a tool that is off open the Tools sub-page;
    every other link opens the AI chat page.
- **`AiSettingsPage` (`ai_settings_page.dart`), top to bottom:**
  1. `AiServicesSection`: installed `ai-chat` plugins, add-service link, and
     `aiRemovedPluginNameProvider` notice when `ai.last_plugin` was removed.
  2. `AiPermissionSection`: default `AiPermission` picker; switching to `auto`
     invokes shared `confirmAutoMode` (`lib/src/ai/ui/auto_mode_confirm.dart`,
     also used by the chat composer picker) while `ai.auto_ask` is true.
  3. `AiInstructionsSection`: standing instructions editor capped at
     `instructionsMaxChars` (`2000` code points, enforced in the controller).
  4. `AiSettingsSubPageRows`: one card with the Tools row
     (`aiToolsOnCountProvider`: groups on), the Skill row
     (`aiSkillsSummaryProvider`: skills, and how many have a bad variable or a
     damaged tool list; no state line while there is no list) and the Prompt
     templates row (`aiPromptsSummaryProvider`: prompts shown and how many hold
     an unknown variable). Something to fix adds a red part and a `KAlertDot`.
  5. `AiHistorySection`: conversation/storage stats and clear-all action.
  6. `AiConfirmSection`: rendered only when `!ref.watch(aiAutoAskProvider)` so
     the user can re-enable the auto-mode confirmation prompt.
- **Sub-pages** (`AiToolsPage`, `AiPromptsPage`; the card sits under a visible
  note, `AiCaptionedCard`):
  - `AiToolsSection`: 12 `ai.tools.<group>` switches plus `ai.var_bypass`.
  - `AiPromptsSection`: `ReorderableToggleList` over `ai.prompts` with reset
    and add/edit links; unknown templates from newer app versions stay in the
    stored list untouched.
- **Skill page (`ai_skills_page.dart`):** the skills by name with the
  "show in /" switch and a ⋮ menu (edit, duplicate, export, delete), then "new
  skill" and "import from a file". Loading and a failed load are rows of their
  own, never the empty note. The import and export entries show only where
  `documentPickerSupportedProvider` is true. Under it, "From the store"
  (`store_skills_section.dart`) lists the installed repository skills with the
  same switch and a button to the store.
- **Repository skills (`screens/skills/`):** `skills/store` (`SkillStorePage`
  on `StoreFrame`), `skills/store/repositories` (the shared `RepositoriesPage`)
  and `skills/store/:installId` (`SkillPage`). `storeSkillViewProvider`
  (`ai/state/store_skill_filter.dart`) searches and filters into update /
  installed / not installed; `flows/skill_store_flows.dart` holds install,
  update, update all and remove for both pages. Update all never stores a
  version the user has to read.
- **Skill files (`skill_import_flow.dart`, `skill_import_dialog.dart`,
  `skill_export_flow.dart`):** one `.md` (`skill_md_codec.dart`) through the
  system dialogs. Import also takes a `.zip` (at most 1 MiB): `readSkillZip`
  (`plugins/domain/package/`) inflates only its `SKILL.md`, refuses a zip that
  carries code, and the dialog counts the files left out. Import reads the
  `SKILL.md`, at most 64 KiB, as strict UTF-8, shows exactly
  what `SkillOps.importDraft` would store (name made free with " (n)",
  description cut to its limit, tool scope as the file says) and stores it
  with `importSkill`, which accepts unfillable variables. Export writes
  `<slug>.md`, asks before replacing (Linux) and discards the target of a
  failed write; the editor's row exports what is on screen without saving.
  `skillFileGateProvider` allows one of these flows at a time.
- **Skill editor page (`skill_editor_page.dart`,
  `skill_editor_sections.dart`):** routes `skills/new`, `skills/:id` and
  `skills/new?copy=:id` (the unsaved form travels as the route's `extra`). It
  shares the prompt editor's guard, footer and `LimitedController`. The form is
  read-only while a write or a reload runs. A skill changed elsewhere offers a reload; one
  deleted elsewhere leaves the typed text for "duplicate" to save.
- **Shared built-in text helpers:** `lib/src/ai/ui/ai_builtin_texts.dart`
  provides localized titles/descriptions for built-in prompt templates and
  variables; both `ai/ui/composer/` and 7 files under `screens/settings/ui/ai/`
  import it directly (there is no duplicate copy in `screens/`).
- **Prompt editor (`prompt_editor_*.dart`, `screens/settings/state/ai_prompt_*.dart`):**
  - State & validation live in `lib/src/screens/settings/state/ai_prompt_editor.dart`.
  - Live preview (`buildPreview` in `lib/src/screens/settings/state/ai_prompt_preview.dart`)
    renders variables using fixed sample data only (never reading the playing
    song), distinguishing `text`, `value`, `input`, `off` (disabled tool group),
    and `unknown`.
  - Discard guard: `promptEditorGuardProvider`
    (`lib/src/screens/settings/state/ai_prompt_editor_guard.dart`) attaches the
    open editor's confirm callback so `onExit` (sidebar/top-bar navigation or
    Back) prompts before discarding unsaved edits.
- **Skill editor state (`screens/settings/state/ai_skill_editor.dart`):**
  `skillEditorProvider(SkillEditorTarget.create | edit | copyOf)` loads the
  skill once (null = gone) and writes through `SkillOps`; a refused write keeps
  the typed text. The page keeps its target in its State: one
  target is one editor. `skillEditorIssuesProvider` is `validateSkill`;
  `skillEditorToolsProvider` gives one none / part / all row per tool group and
  the stored names no tool has. An untouched tool list is saved as stored.
- **Plugin pages integration:** the remove dialog in `screens/plugins/remove/`
  says that an `ai-chat` plugin's conversations are kept; it shows no usage or
  conversation count.
