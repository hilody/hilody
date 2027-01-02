import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart' show CancelToken;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/membership/saved_items.dart'
    show SavedItemSnapshot;
import '../../../library/state/membership/membership_providers.dart';
import '../../../library/ui/membership/membership_texts.dart'
    show saveItemToastText;
import '../../../library/ui/membership/saved_item_flows.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/paging/card_page_merge.dart' show maxPagedRows;
import '../../state/actions/online_library_state.dart' show savedItemKindOf;
import '../../state/actions/online_save_playlist.dart';
import '../../state/actions/save_install_guard.dart';
import '../../state/actions/save_all_loader.dart';
import '../../state/online_browse_providers.dart';
import '../../state/online_data_providers.dart' show onlineTrackWriterProvider;
import '../../state/match/match_all.dart' show maxMatchedSongs;
import '../detail/detail_lines.dart' show detailFallbackName;
import '../match/playable_ids.dart';
import 'save_playlist_dialog.dart';
import 'save_snapshot.dart';

export 'save_snapshot.dart';

final _log = Logger('online.save_flow');

/// Per-[ProviderContainer] in-flight guard preventing overlapping async runs
/// for the same key.
final class _ContainerActionGuard {
  _ContainerActionGuard(String debugName)
    : _running = Expando<Set<Object>>(debugName);

  final Expando<Set<Object>> _running;

  Future<void> run(
    ProviderContainer container,
    Object id,
    Future<void> Function() action,
  ) async {
    final running = _running[container] ??= <Object>{};
    if (!running.add(id)) return;
    try {
      await action();
    } finally {
      running.remove(id);
    }
  }
}

/// A keep read running longer than this says so.
const _sayReadingAfter = Duration(seconds: 1);

/// Shows the bar of each running [KeepTarget.loadIds] read again, per app
/// container.
final _keeping = Expando<Map<Object, VoidCallback>>('online keeps running');

/// [load] as a [KeepTarget.loadIds] for [id], with a bar while it takes long.
/// Only its Cancel cancels the token and gives null at once, whatever [load]
/// does later: leaving the page the user pressed on does not. A second call while the first runs brings the
/// bar back and gives null, so nothing is kept twice. [root] is the root
/// navigator's context.
Future<List<int>?> Function() guardedKeepIds(
  ProviderContainer container,
  BuildContext root,
  Object id,
  Future<List<int>?> Function(CancelToken cancel) load,
) => () async {
  final running = _keeping[container] ??= {};
  if (running[id] case final showAgain?) {
    showAgain();
    return null;
  }
  final l10n = AppLocalizations.of(root);
  final messenger = ScaffoldMessenger.maybeOf(root);
  final cancel = CancelToken();
  final cancelled = Completer<List<int>?>();
  cancel.listen(() => cancelled.complete(null));
  final done = Completer<void>();
  Timer? timer;
  void showBar() {
    timer?.cancel();
    showAppSnackBarOn(
      messenger,
      l10n.cloudKeepReading,
      actionLabel: l10n.onlineSaveCancel,
      onAction: cancel.cancel,
      persistent: true,
      until: done.future,
    );
  }

  running[id] = showBar;
  timer = Timer(_sayReadingAfter, showBar);
  try {
    return await Future.any([load(cancel), cancelled.future]);
  } finally {
    timer.cancel();
    done.complete();
    running.remove(id);
  }
};

/// Saves [snapshot] as a new playlist and says so. No `next` to follow: it
/// saves at once. Otherwise a dialog loads the pages first; Huỷ, Esc, Back or
/// the scrim write nothing. [root] is the root navigator's context and
/// [container] the app's: both outlive the page the user pressed on.
Future<void> saveAsNewPlaylist(
  ProviderContainer container,
  BuildContext root,
  SaveSnapshot snapshot,
) => guardOnlinePlaylistSave(
  container,
  snapshot.key,
  () => _saveAsNewPlaylist(container, root, snapshot),
);

/// Pages and collections whose save-as-playlist is running now, per app
/// container.
final _saving = _ContainerActionGuard('online saves running');

/// Runs [run] only if no save-as-playlist for [id] is already in flight on
/// [container]. A second tap while the first runs does nothing.
Future<void> guardOnlinePlaylistSave(
  ProviderContainer container,
  Object id,
  Future<void> Function() run,
) => _saving.run(container, id, run);

/// Key for the per-collection in-flight guard on online library saves.
typedef LibrarySaveId = ({
  String installId,
  OnlineCardKind kind,
  String remoteId,
});

/// Collections whose library save (fetch, paged load, or write) is running now,
/// per app container.
final _savingToLibrary = _ContainerActionGuard('online library saves running');

/// Runs [run] only if no library save for [id] is already in flight on
/// [container]. A second tap while the first runs does nothing.
Future<void> guardOnlineLibrarySave(
  ProviderContainer container,
  Object id,
  Future<void> Function() run,
) => _savingToLibrary.run(container, id, run);

/// Saves an online album or playlist [snapshot] to the library (and its songs
/// into Library membership). Paged playlists reuse the loader dialog with
/// library wording. Guarded per `(installId, kind, remoteId)`.
Future<void> saveToLibrary(
  ProviderContainer container,
  BuildContext root,
  SaveSnapshot snapshot, {
  String artistLine = '',
  int? year,
  bool alreadyCapped = false,
}) => guardOnlineLibrarySave(
  container,
  (
    installId: snapshot.key.browse.installId,
    kind: snapshot.key.kind,
    remoteId: snapshot.key.id,
  ),
  () => saveToLibraryGuarded(
    container,
    root,
    snapshot,
    artistLine: artistLine,
    year: year,
    alreadyCapped: alreadyCapped,
  ),
);

/// Same as [saveToLibrary] when the caller already holds
/// [guardOnlineLibrarySave] (e.g. covering a card detail fetch beforehand).
Future<void> saveToLibraryGuarded(
  ProviderContainer container,
  BuildContext root,
  SaveSnapshot snapshot, {
  String artistLine = '',
  int? year,
  bool alreadyCapped = false,
}) async {
  final savedKind = savedItemKindOf(snapshot.key.kind);
  if (savedKind == null) return;
  final l10n = AppLocalizations.of(root);
  final messenger = ScaffoldMessenger.maybeOf(root);
  if (messenger == null) return;
  final installId = snapshot.key.browse.installId;

  List<OnlineCard> cards;
  bool capped;
  bool complete;
  final paged = snapshot.next != null;
  if (paged) {
    final loaded = await _loadAllPages(
      container,
      root,
      messenger,
      l10n,
      snapshot,
      forLibrary: true,
    );
    if (loaded == null) return;
    cards = saveCardsWithTail(loaded.cards, const []);
    final overflow =
        loaded.truncated ||
        loaded.stoppedEarly ||
        snapshot.total == null ||
        snapshot.total! > maxPagedRows;
    capped = overflow && cards.length >= maxPagedRows;
    complete = !capped && !loaded.stoppedEarly && !loaded.truncated;
  } else {
    cards = saveCardsWithTail(snapshot.cards, const []);
    final overflow =
        saveCardsExceedCap(snapshot.cards, const []) ||
        alreadyCapped ||
        (snapshot.total ?? 0) > maxPagedRows;
    capped = overflow && cards.length >= maxPagedRows;
    complete = !capped && !alreadyCapped;
  }
  if (!root.mounted) return;
  // No saved album for a view-only source: saved items hold their own source's
  // songs. The versions go into the library one by one.
  if (isViewOnlySource(container, installId)) {
    await _matchAndAdd(
      container,
      root,
      messenger,
      installId,
      snapshot.title,
      cards,
    );
    return;
  }
  final writer = container.read(onlineTrackWriterProvider);
  final itemSnapshot = SavedItemSnapshot(
    title: snapshot.title,
    artistLine: artistLine,
    year: year,
    trackCount: cards.length,
    capped: capped,
  );
  await saveItemAndSay(
    root,
    () => writer.saveItem(
      installId,
      kind: savedKind,
      remoteId: snapshot.key.id,
      snapshot: itemSnapshot,
      cards: cards,
      complete: complete,
      capped: capped,
    ),
    name: snapshot.title,
    paged: paged,
    cap: maxPagedRows,
  );
}

Future<({List<OnlineCard> cards, bool truncated, bool stoppedEarly})?>
_loadAllPages(
  ProviderContainer container,
  BuildContext root,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  SaveSnapshot snapshot, {
  required bool forLibrary,
}) async {
  final installId = snapshot.key.browse.installId;
  final scripts = container.read(onlineSourceScriptsProvider(installId));
  if (scripts is! SourceReady) {
    showAppSnackBarOn(
      messenger,
      forLibrary ? l10n.libraryAddToLibraryFailed : l10n.playlistSaveFailed,
    );
    return null;
  }
  late final SaveAllLoader loader;
  final guard = SaveInstallGuard(
    container,
    snapshot.key,
    onLost: () => loader.markGone(),
  );
  loader = SaveAllLoader(
    client: container.read(onlineBrowseClientProvider),
    scripts: scripts.scripts,
    key: snapshot.key,
    cards: snapshot.cards,
    next: snapshot.next,
    albumTitle: snapshot.title,
    seenNext: snapshot.seenNext,
    pages: snapshot.pages,
    isCurrent: () => guard.current,
  );
  try {
    await showSavePlaylistDialog(
      root,
      loader: loader,
      name: snapshot.title,
      sourceName: snapshot.sourceName,
      total: snapshot.total,
      forLibrary: forLibrary,
    );
    // The cancel flag is read after the last await, right before the write.
    final state = loader.state.value;
    if (state is SaveFailed) {
      if (messenger.mounted) {
        showAppSnackBarOn(
          messenger,
          forLibrary ? l10n.onlineAddToLibraryNothing : l10n.onlineSaveNothing,
        );
      }
      return null;
    }
    if (loader.cancelled || state is! SaveDone) {
      if (messenger.mounted) {
        showAppSnackBarOn(
          messenger,
          forLibrary
              ? l10n.onlineAddToLibraryCancelled
              : l10n.onlineSaveCancelled,
        );
      }
      return null;
    }
    if (!guard.current) {
      if (messenger.mounted) {
        showAppSnackBarOn(
          messenger,
          forLibrary ? l10n.libraryAddToLibraryFailed : l10n.playlistSaveFailed,
        );
      }
      return null;
    }
    return (
      cards: state.cards,
      truncated: state.truncated,
      stoppedEarly: state.stoppedEarly,
    );
  } finally {
    guard.dispose();
    loader.dispose();
  }
}

Future<void> _saveAsNewPlaylist(
  ProviderContainer container,
  BuildContext root,
  SaveSnapshot snapshot,
) async {
  final l10n = AppLocalizations.of(root);
  final messenger = ScaffoldMessenger.maybeOf(root);
  if (messenger == null) return;
  final installId = snapshot.key.browse.installId;
  final fallback = detailFallbackName(
    l10n,
    snapshot.key.kind,
    snapshot.sourceName,
  );
  var cards = saveCardsWithTail(snapshot.cards, snapshot.tail);
  var stoppedEarly = false;
  final bool overflow;
  if (snapshot.next != null) {
    final loaded = await _loadAllPages(
      container,
      root,
      messenger,
      l10n,
      snapshot,
      forLibrary: false,
    );
    if (loaded == null) return;
    cards = saveCardsWithTail(loaded.cards, snapshot.tail);
    stoppedEarly = loaded.stoppedEarly;
    // The loader stops at the cap without knowing whether more followed,
    // so an unknown total counts as cut off.
    overflow =
        loaded.truncated ||
        loaded.stoppedEarly ||
        saveCardsExceedCap(loaded.cards, snapshot.tail) ||
        snapshot.total == null ||
        snapshot.total! > maxPagedRows;
  } else {
    // Nothing more to follow: only a known larger total or extra cards cut
    // the list.
    overflow =
        saveCardsExceedCap(snapshot.cards, snapshot.tail) ||
        (snapshot.total ?? 0) > maxPagedRows;
  }
  if (!root.mounted) return;
  if (isViewOnlySource(container, installId)) {
    await _matchAndSave(
      container,
      root,
      messenger,
      installId,
      snapshot.title,
      fallback,
      cards,
      stoppedEarly: stoppedEarly,
    );
    return;
  }
  await _saveAndSay(
    container,
    messenger,
    l10n,
    installId,
    snapshot.title,
    fallback,
    cards,
    overflow: overflow,
    stoppedEarly: stoppedEarly,
  );
}

/// [_saveAndSay] for a view-only source: the playlist holds the versions.
Future<void> _matchAndSave(
  ProviderContainer container,
  BuildContext root,
  ScaffoldMessengerState messenger,
  String installId,
  String title,
  String fallback,
  List<OnlineCard> cards, {
  required bool stoppedEarly,
}) async {
  final l10n = AppLocalizations.of(root);
  final matched = await matchAll(
    root,
    container,
    installId,
    cards,
    title: l10n.onlineSaveAsNewPlaylist,
    name: title,
    cancelled: l10n.onlineSaveCancelled,
    failed: l10n.onlineSaveNothing,
  );
  if (matched == null) return;
  if (matched.ids.isEmpty) {
    if (messenger.mounted) {
      showAppSnackBarOn(
        messenger,
        noMatchText(l10n, l10n.onlineSaveNothing, matched),
      );
    }
    return;
  }
  final saver = container.read(onlineSavePlaylistProvider);
  final result = await saver.saveTracks(
    title: title,
    fallbackName: fallback,
    ids: matched.ids,
  );
  if (!messenger.mounted) return;
  switch (result) {
    case PlaylistNotSaved():
      showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
    case PlaylistSaved(:final name, :final count):
      showAppSnackBarOn(
        messenger,
        [
          matched.capped
              ? l10n.onlineSavedCapped(name, maxMatchedSongs)
              : stoppedEarly
              ? l10n.onlineSavedCutShort(name, count)
              : l10n.onlineMatchSaved(count),
          ?matchedNote(l10n, matched, capped: false),
        ].join(' '),
        actionLabel: l10n.libraryMenuUndo,
        onAction: () => unawaited(_undo(saver, messenger, l10n, result)),
      );
  }
}

/// Adds the versions of a view-only album or playlist to the library.
Future<void> _matchAndAdd(
  ProviderContainer container,
  BuildContext root,
  ScaffoldMessengerState messenger,
  String installId,
  String title,
  List<OnlineCard> cards,
) async {
  final l10n = AppLocalizations.of(root);
  final matched = await matchAll(
    root,
    container,
    installId,
    cards,
    title: l10n.libraryMenuAddToLibrary,
    name: title,
    cancelled: l10n.onlineAddToLibraryCancelled,
    failed: l10n.onlineAddToLibraryNothing,
  );
  if (matched == null) return;
  String text;
  if (matched.ids.isEmpty) {
    text = noMatchText(l10n, l10n.onlineAddToLibraryNothing, matched);
  } else {
    try {
      final r = await container
          .read(libraryMembershipProvider)
          .addRemote(matched.ids, DateTime.now().millisecondsSinceEpoch);
      // A version that is a file of the Library was there already too.
      final done = saveItemToastText(
        l10n,
        (
          added: r.added + r.already + r.notRemote,
          already: 0,
          capped: matched.capped,
        ),
        name: title,
        cap: maxMatchedSongs,
      );
      final note = matchedNote(l10n, matched, capped: false);
      text = note == null
          ? done
          : '${done.endsWith('.') ? done : '$done.'} $note';
    } on Object catch (e) {
      _log.warning('add to library failed: ${e.runtimeType}');
      text = l10n.libraryAddToLibraryFailed;
    }
  }
  if (messenger.mounted) showAppSnackBarOn(messenger, text);
}

Future<void> _saveAndSay(
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  String installId,
  String title,
  String fallback,
  List<OnlineCard> cards, {
  required bool overflow,
  bool stoppedEarly = false,
}) async {
  final saver = container.read(onlineSavePlaylistProvider);
  final result = await saver.save(
    installId,
    title: title,
    fallbackName: fallback,
    cards: cards,
  );
  if (!messenger.mounted) return;
  switch (result) {
    case PlaylistNotSaved():
      showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
    case PlaylistSaved(:final name, :final count):
      // Capped = the list may be longer than what was kept and the save
      // reached the cap.
      final capped = overflow && count >= maxPagedRows;
      showAppSnackBarOn(
        messenger,
        capped
            ? l10n.onlineSavedCapped(name, maxPagedRows)
            : stoppedEarly
            ? l10n.onlineSavedCutShort(name, count)
            : l10n.onlineSaved(name, count),
        actionLabel: l10n.libraryMenuUndo,
        onAction: () => unawaited(_undo(saver, messenger, l10n, result)),
      );
  }
}

Future<void> _undo(
  OnlineSavePlaylist saver,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  PlaylistSaved saved,
) async {
  try {
    final undone = await saver.undo(saved);
    if (messenger.mounted) {
      showAppSnackBarOn(
        messenger,
        undone ? l10n.onlineSaveUndone : l10n.plScreensDeleteFailed,
      );
    }
  } on Object catch (e) {
    _log.warning('undo failed: ${e.runtimeType}');
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.plScreensDeleteFailed);
    }
  }
}
