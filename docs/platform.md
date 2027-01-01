# Platform layer and native channels

Read this file when changing OS abstractions in `lib/src/platform/` or native
channel handlers under `android/`, `ios/`, or `linux/`. Every OS difference
sits behind a `platform/domain/` interface with one provider file in
`lib/src/platform/state/` and platform implementations in `lib/src/platform/data/`.
For module DAG rules and Android backup exclusions, see
[ARCHITECTURE.md](../ARCHITECTURE.md).

## Platform interfaces

| Interface (`lib/src/platform/domain/`) | Provider (`lib/src/platform/state/`) | Android | iOS | Linux |
|---|---|---|---|---|
| `AppPaths` | `appPathsProvider` (bootstrap override) | `AndroidAppPaths` (AppSupport `data`/`config`, AppCache) | `IosAppPaths` (AppSupport `data`/`config`, AppCache; never `Documents`) | `LinuxAppPaths` (XDG base dirs + `hilody`) |
| `SettingsStore`, `SettingsSaveStatus` | `settingsStoreProvider`, `settingsSaveFailingProvider` | `JsonSettingsStore` (`configDir/settings.json`) | `JsonSettingsStore` | `JsonSettingsStore` |
| `SecretStore` | `secretStoreProvider` | `KeyringSecretStore` (`flutter_secure_storage`, own namespace) | `KeyringSecretStore` | `KeyringSecretStore` (libsecret) |
| `DeviceIdSource` | `deviceIdProvider` (bootstrap override) | `FileDeviceId` (`dataDir/device_id`) | `FileDeviceId` | `FileDeviceId` |
| `StorageVolumes` | `storageVolumesProvider` | `AndroidStorageVolumes` | `IosStorageVolumes` (startup override using `Documents` root) | `LinuxStorageVolumes` |
| `LocalAudioCatalog` | `localAudioCatalogProvider` | `MediaStoreAudioCatalog` (`hilody/media_store`) | `DocumentsAudioCatalog` (`hilody/documents` + security-scoped bookmarks) | `LinuxAudioCatalog` (filesystem walk) |
| `MediaPermissions` | `mediaPermissionsProvider`, `mediaPermissionStateProvider` | `AndroidMediaPermissions` (`permission_handler` + `sdkInt`) | `NoMediaPermissions` | `NoMediaPermissions` |
| `MediaControls` | `mediaControlsProvider` | `AndroidMediaControls` (`audio_service` + `audio_session`) | `AndroidMediaControls` (`audio_service` + `audio_session`) | `MprisMediaControls` (D-Bus MPRIS 2.2) |
| `SystemAudio` | `systemAudioProvider` | `AndroidSystemAudio` (`hilody/system_audio` + `/events`) | `NoSystemAudio` (`available: false`) | `NoSystemAudio` (`available: false`) |
| `NetworkCost` | `networkCostProvider` | `ChannelNetworkCost` (`hilody/network_cost`) | `ChannelNetworkCost` (`hilody/network_cost`) | `LinuxNetworkCost` (D-Bus NetworkManager) |
| `BackgroundTasks` | `backgroundTasksProvider` | `ChannelBackgroundTasks` (`hilody/background_task` + `/events`) | `UnsupportedBackgroundTasks` (`supported: false`) | `UnsupportedBackgroundTasks` (`supported: false`) |
| `DocumentPicker` | `documentPickerProvider` (`documentPickerSupported`) | `AndroidDocumentPicker` (`hilody/documents` SAF) | `IosDocumentPicker` (`hilody/documents` UIDocumentPicker) | `LinuxDocumentPicker` (`file_selector` + `dart:io`) |
| `ImageFilePicker` | `imageFilePickerProvider` | `GalleryImageFilePicker` (`image_picker`) | `GalleryImageFilePicker` (`image_picker`) | `LinuxImageFilePicker` (`file_selector`) |
| `FileManager` | `fileManagerProvider` | `UnsupportedFileManager` (`canReveal: false`, `canTrash: false`) | `UnsupportedFileManager` (`canReveal: false`, `canTrash: false`) | `LinuxFileManager` (`org.freedesktop.FileManager1` + `xdg-open` fallback; `canTrash: true`) |
| `LinkOpener`, `ExternalLinkOpener` | `linkOpenerProvider`, `externalLinkOpenerProvider` | `ChannelLinkOpener` (`hilody/links`) | `ChannelLinkOpener` (`hilody/links`) | `LinuxLinkOpener` (`gio open` then `xdg-open`; no share sheet) |
| `SecureScreen` | `secureScreenProvider` | `ChannelSecureScreen` (`hilody/secure_screen`) | `UnsupportedSecureScreen` | `UnsupportedSecureScreen` |
| `WindowCloseGuard` | `windowCloseGuardProvider` | `NoopWindowCloseGuard` | `NoopWindowCloseGuard` | `LinuxWindowCloseGuard` (`window_manager`) |

The id names one install on one device: it is out of backups and device
transfers (Android backup rules; iOS `excludeFromBackup`, set at each start).
Restored play history keeps the old id, new listens get the new one.

Additional platform helpers:

- Site cookies (`lib/src/platform/data/web_session_cookies.dart`,
  `webCookieStoreProvider`): the WebView's cookie jar and site storage behind
  `WebCookieStore`; the rules are in `lib/src/platform/domain/web_cookies.dart`.
- In-app web page (`lib/src/platform/ui/platform_web_view.dart`, with the file
  above the only importers of the WebView packages): a `WebViewSession` holds one page from its
  opening to `close()`, a `PlatformWebView` shows it. Android and iOS only
  (`webViewSupportedProvider`). The app depends on the `flutter_inappwebview_*`
  platform packages, not the umbrella package, so Linux builds carry no WebView.
  Android draws the view through a texture (no hybrid composition), so that a
  dragged page moves smoothly.
  The main frame opens `https` only; sub-frames also `data:`, `blob:`, `about:`.
  A form posted to `http` is not asked about on Android: that it loads nothing
  relies on the app not allowing cleartext traffic (no `usesCleartextTraffic`,
  no network security config that permits it), so do not turn that on.
  Screen state and typed addresses are plain Dart in
  `lib/src/platform/domain/web_view.dart`. `close()` loads `about:blank` (at
  most 1 s) before the view is destroyed; a page too busy to get there has its
  render process ended on Android (at most 1 s more), or the next page would
  wait for it. `WebViewState.errorPage` is set while the engine draws its own
  error page, also after `error` is gone, until a real page is on screen: keep
  the view covered then. A load that ends without a page (■, download) brings
  the error back. Wait for `close()` before removing the widget: a stuck page
  removed without it still blocks the next one until the app restarts.
  Dialogs and downloads of the page are handed to the caller. In the background,
  or while `PlatformWebView.paused` (the minimised page), Android pauses the
  page; iOS has no such call, so the page's media is suspended. It runs again
  once neither reason is left. A page's file field answers "no file" on Android; iOS shows its own
  picker, which the package cannot turn off. Tests use
  `test/support/fake_web_view.dart`.

- `loadNativeLibrary` (`lib/src/platform/data/native_library.dart`): initializes
  `RustLib` (opens `rust_lib_hilody.framework/rust_lib_hilody` on iOS) and
  exposes crate versions via `nativeVersionsProvider`.
- `ImageDropTarget` (`lib/src/platform/ui/image_drop_target.dart`): accepts
  dropped local image files via `desktop_drop` on Linux; passthrough elsewhere.
- `resolveEdgeToEdge` / `resendOverlayStyle` (`lib/src/platform/data/edge_to_edge.dart`,
  `edgeToEdgeProvider`): enables `SystemUiMode.edgeToEdge` on Android API 29+.
  Because the window mode and system bar overlay style belong to the Activity
  (and are lost when a new Activity attaches to a cached engine kept alive by
  the audio service), `HilodyApp` calls `edgeToEdgeProvider.notifier.reapply()`
  on every `resumed` lifecycle event, ending with `resendOverlayStyle()`.

## Android native channels

`MainActivity` (`android/app/src/main/kotlin/io/github/hilody/hilody/MainActivity.kt`)
extends `AudioServiceActivity`, binds hardware volume keys to
`AudioManager.STREAM_MUSIC`, refreshes `SystemAudioChannel` on `onResume`, and
registers its channels in `configureFlutterEngine`:

| Channel | Native owner | Dart caller | Methods / events |
|---|---|---|---|
| `hilody/media_store` | `MediaStoreChannel.kt` | `MediaStoreChannelClient` (`lib/src/platform/data/media_store/media_store_channel_client.dart`) | `sdkInt`, `primaryRoot`, `scanFolders` (single-flight, API 29+, 3 min watchdog), `listAudio`, `listLyrics`, `audioFolders` (3-thread daemon pool; returns parallel lists) |
| `hilody/documents` | `DocumentChannel.kt` | `DocumentChannel` (`lib/src/platform/data/document_channel.dart`), `AndroidDocumentPicker` | `open` (`ACTION_OPEN_DOCUMENT`), `create` (`ACTION_CREATE_DOCUMENT`), `read` (bounded `max` bytes -> `too_large`), `readFile` (copies the document into a file of the app by path in 64 KiB pieces, at most `max` bytes -> `too_large`; a full storage is `no_space`; no half file stays; 10 min deadline), `write` (`wt` fallback `w`), `writeFile` (copies a file of the app by path in 64 KiB pieces, reads the document back and compares SHA-256; a full storage is `no_space`, a failure before the document was opened `not_opened`, a read back that differs `mismatch`; Dart logs the code, never the message), `discard` (`deleteDocument`, answers whether it deleted). `create` also answers `hadContent` (size above 0 or unknown, or a first byte that can be read): the dialog can return an existing document to overwrite, which `discard` never deletes. Process-level object holding a weak Activity across recreations. |
| `hilody/links` | `LinkChannel.kt` | `ChannelLinkOpener` (`lib/src/platform/data/link_opener_channel.dart`) | `open({url})` -> `bool`. Enforces `https`, non-empty host, no userinfo/`@`; never logs the URL; starts `ACTION_VIEW` with `FLAG_ACTIVITY_NEW_TASK`. `share({url})` -> `bool`: same checks, `ACTION_SEND` (`text/plain`) in a chooser. `openExternal({url})` -> `bool`: like `open`, also takes `http` (same host rule) and any `tg:` link. |
| `hilody/secure_screen` | `SecureScreenChannel.kt` | `ChannelSecureScreen` (`lib/src/platform/data/secure_screen_channel.dart`) | `set({secure})`: adds or clears `FLAG_SECURE` on the activity's window; the wish is put back on a re-created activity and dropped with a new engine. Dart counts the holds. |
| `hilody/network_cost` | `NetworkCostChannel.kt` | `ChannelNetworkCost` (`lib/src/platform/data/network_cost/network_cost_channel.dart`) | EventChannel emitting `unmetered`, `metered`, `offline`, or `unknown` via `ConnectivityManager` (`ACCESS_NETWORK_STATE`). The system callback is registered only while Dart listens; the channel once per engine. |
| `hilody/system_audio`, `hilody/system_audio/events` | `SystemAudioChannel.kt`, `SystemAudioReader.kt`, `OutputSwitcher.kt` | `AndroidSystemAudio` (`lib/src/platform/data/system_audio/android_system_audio.dart`) | Methods: `setVolume`, `step`, `setMuted` (each replies with the read-back state), `showVolumePanel`, `openOutputSwitcher`. Events: deduped state maps while Dart listens (broadcasts, `AudioDeviceCallback`, `MediaRouter`). Registered once per engine. |

### Background task

`hilody/background_task` (`BackgroundTaskChannel.kt`: `show`, `end`,
`askForNotices`; `/events`: `{task, event}` with `action`, `opened`,
`timedOut`) runs `BackgroundTaskService`, one foreground service for all tasks
(not exported, `START_NOT_STICKY`). All words of a notice come from the Dart
caller.

- A caller takes `backgroundTasksProvider.task(id, work: ...)`. Each task has its
  own notice, notice channel (`<app id>.background_task.<id>`), button, tap,
  `last` notice and events. The id is a fixed name, not one per run, or channels
  pile up in the system settings.
- `BackgroundWork` decides the service type, so the system's limits
  (`transfer`: `dataSync`, `serve`: `connectedDevice`). The service has the
  types of all running tasks; it gives `dataSync` up with the last `transfer`.
- The service is in the foreground with the notice of one task. When that task
  ends it moves to another one's; the last `end` stops the service.
- It holds a partial wake lock of 11 minutes, renewed by every `show` of any
  task. A caller doing long work calls `show` more often than that.
- It never outlives the Flutter engine: all tasks end when the app is removed
  from Recents and when the engine is destroyed. On the system's time limit every
  `transfer` task ends and gets `timedOut`; the others go on.
- Back on the first page moves the app to the background while a task runs.
- `show` answers `false` when Android refuses the start (app not on screen, or
  the daily `dataSync` time used up); the task's `last` notice then stays.
- Notice channels are low importance (no sound, no vibration), apart from the
  playback one. Each task's updates are posted at most once a second, the last
  one always.
- `opened` is held until its task's `events` is listened to, also after a tap
  that started the app.
- `askForNotices` asks for `POST_NOTIFICATIONS` once (Android 13+, remembered in
  SharedPreferences); before that it answers whether notices are enabled.

`hilody/web_data` (`WebDataChannel.kt`, called from
`lib/src/platform/data/web_data_channel.dart`) has one method, `clear`: it
removes the data of all web pages with `WebStorageCompat.deleteBrowsingData`
and answers `true`, `false` when the installed WebView cannot (Dart then deletes
cookies, web storage and cache through the package), or an error.
The Cookie box of the plugin page uses three more methods on Android:
`clearSite` (`WebStorageCompat.deleteBrowsingDataForSite`: the whole
registrable domain; `false` when the WebView cannot), `cookies` (the raw lines
of `CookieManagerCompat.getCookieInfo`, or `name=value` pairs on a WebView
without it) and `setCookie` (one `Set-Cookie` line, then `flush`). Dart parses
and builds the lines in `web_session_cookies.dart`; iOS uses the WebView package
instead.

`hilody/web_view` (`WebViewChannel.kt`, called from
`lib/src/platform/data/web_view_channel.dart`) has two methods, both with
the id of the platform view. `blockFullscreen` wraps the package's chrome client
in one without the full screen callbacks, so the page reports `fullscreenEnabled`
false and nothing can cover the app. It is called before the first load; when it
fails, nothing is loaded and the screen gets `unavailable`. iOS does it with
`isElementFullscreenEnabled: false`. The same call makes sure the view is
destroyed right after the package disposed it: the package waits for an empty
page, and a render process that dies meanwhile takes the app down.
`terminateRenderer` ends the render process of a page that no longer answers.

`OutputSwitcher.kt` selects the system output picker by Android API level and
falls through on failure: API 34+ `MediaRouter2.showSystemOutputSwitcher()`,
API 31-33 SystemUI broadcast, API 30 system Settings media-output panel, and
Bluetooth settings as final fallback.

`initAndroidMediaSession` (`lib/src/platform/state/media_controls_provider.dart`)
runs once per process for Android and iOS, keeping
`androidStopForegroundOnPause: false` so Android 12+ can resume from the
background without foreground-service restrictions.

## iOS native channels and runtime notes

`AppDelegate.swift` (`ios/Runner/AppDelegate.swift`) registers four channels
inside `didInitializeImplicitFlutterEngine`:

| Channel | Native owner | Dart caller | Methods / events |
|---|---|---|---|
| `hilody/documents` | `DocumentChannel.swift` | `DocumentChannel`, `IosDocumentPicker`, `DocumentsAudioCatalog`, `excludeFromBackup` | `pickFolder` (optional security-scoped bookmark when external to container), `openAccess` (batch resolve + renew bookmarks, 4 s deadline, skips `.Trash`), `adoptAccess`, `discardAccess` (releases a picked folder that was not adopted), `closeAccess`, `open`, `export` (temp copy via `UIDocumentPickerViewController`), `read` (bounded `NSFileCoordinator`, 30 s timeout), `discard` (no-op; `writeFile` is `unsupported`, export takes the whole file), `excludeFromBackup` (leaves one file out of backups); `create` returns `unavailable`, `write` returns `unsupported` |
| `hilody/links` | `LinkChannel.swift` | `ChannelLinkOpener` | `open({url})` -> `bool`. Same `https`/no-userinfo rule and no-logging invariant as Android; calls `UIApplication.shared.open`. `share({url})` -> `bool`: same checks, `UIActivityViewController` over the top view controller of the active scene (anchored for iPad); `true` once the sheet is up, `false` when there is nowhere to present it. `openExternal({url})` -> `bool`: like `open`, also takes `http` (same host rule) and any `tg:` link. |
| `hilody/network_cost` | `NetworkCostChannel.swift` | `ChannelNetworkCost` | EventChannel backed by `NWPathMonitor` while Dart listens (`unsatisfied` -> `offline`, `isExpensive || isConstrained` -> `metered`, else `unmetered`). |
| `hilody/web_data` | `WebDataChannel.swift` | `clearWebsiteData` | `clear` -> `true`: every data type of the default `WKWebsiteDataStore`. |

Key iOS configuration and lifecycle invariants:

- `ios/Runner/Info.plist` enables `UIBackgroundModes: [audio]`,
  `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace` (exposes the
  Hilody folder in the Files app), `NSPhotoLibraryUsageDescription`,
  `NSCameraUsageDescription` and `NSMicrophoneUsageDescription` (the file field of
  an in-app web page offers "Take Photo or Video"),
  `NSPhotoLibraryAddUsageDescription` ("Save to Photos" on a picture of the page;
  without these three iOS ends the app),
  and `NSLocalNetworkUsageDescription` (LAN user sources; refusal surfaces as
  `unreachable`).
- `lib/hilody_ios_start.dart` (`recoverOldDatabase`) protects user music in
  `Documents` during pre-release schema changes by moving an incompatible DB
  and its companion folders aside instead of requiring reinstall.

## Linux runner and desktop services

Linux uses the standard GTK runner (`linux/runner/my_application.cc`,
`G_APPLICATION_NON_UNIQUE`, no custom MethodChannels) and communicates with
desktop services directly from Dart:

- **MPRIS 2.2** (`lib/src/platform/data/media_controls/mpris/`): acquires
  `org.mpris.MediaPlayer2.hilody` on the session bus, falling back to
  `.instance<pid>` and `.instance<pid>_1..5` (`mpris_bus_name.dart`) so
  multiple instances or hot restarts do not collide. Coalesces property updates
  over 150 ms (`mprisCoalesceWindow`).
- **Window close guard** (`LinuxWindowCloseGuard`): intercepts close via
  `window_manager` (which disconnects Flutter's `onExitRequested`), hides the
  window, runs the capped flush, destroys the window (1 s timeout), and calls
  `exit(0)`. A second close during flush exits immediately.
- **File manager** (`LinuxFileManager`): calls `org.freedesktop.FileManager1`
  (`ShowItems` / `ShowFolders`, 5 s timeout) over the session bus, falling back
  to `xdg-open`.
- **Link opener** (`LinuxLinkOpener`): runs `gio open`, then `xdg-open` with
  stderr/stdout redirected to `/dev/null` so the URL is never printed (2 s
  timeout). `share` answers `false`: the desktop has no share sheet.
  `openExternal` hands over `http` and `tg:` links the same way.
- **Network cost** (`LinuxNetworkCost`): reads `org.freedesktop.NetworkManager`
  `State` and `Metered` properties on the system bus; treats unreadable or
  unknown desktop state as `unmetered`.
