import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/paging/card_page_merge.dart' show maxPagedRows;
import '../../state/actions/online_save_playlist.dart';
import '../../state/actions/save_install_guard.dart';
import '../../state/actions/save_all_loader.dart';
import '../../state/detail/detail_key.dart';
import '../../state/online_browse_providers.dart';
import '../detail/detail_lines.dart' show detailFallbackName;
import 'save_playlist_dialog.dart';
import 'save_snapshot.dart';

export 'save_snapshot.dart';

final _log = Logger('online.save_flow');

/// Saves [snapshot] as a new playlist and says so. No `next` to follow: it
/// saves at once. Otherwise a dialog loads the pages first; Huỷ, Esc, Back or
/// the scrim write nothing. [root] is the root navigator's context and
/// [container] the app's: both outlive the page the user pressed on.
Future<void> saveAsNewPlaylist(
  ProviderContainer container,
  BuildContext root,
  SaveSnapshot snapshot,
) async {
  // One save per page at a time: a second trigger while it runs (a double
  // tap, a tap on the closing menu) writes nothing.
  final saving = _saving[container] ??= <DetailKey>{};
  if (!saving.add(snapshot.key)) return;
  try {
    await _saveAsNewPlaylist(container, root, snapshot);
  } finally {
    saving.remove(snapshot.key);
  }
}

/// Pages whose save is running now, per app container.
final _saving = Expando<Set<DetailKey>>('online saves running');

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
  if (snapshot.next != null) {
    final scripts = container.read(onlineSourceScriptsProvider(installId));
    if (scripts is! SourceReady) {
      showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
      return;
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
      );
      // The cancel flag is read after the last await, right before the write.
      final state = loader.state.value;
      if (state is SaveFailed) {
        showAppSnackBarOn(messenger, l10n.onlineSaveNothing);
        return;
      }
      if (loader.cancelled || state is! SaveDone) {
        showAppSnackBarOn(messenger, l10n.onlineSaveCancelled);
        return;
      }
      if (!guard.current) {
        showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
        return;
      }
      cards = saveCardsWithTail(state.cards, snapshot.tail);
      // The loader stops at the cap without knowing whether more followed,
      // so an unknown total counts as cut off.
      final overflow =
          state.truncated ||
          saveCardsExceedCap(state.cards, snapshot.tail) ||
          snapshot.total == null ||
          snapshot.total! > maxPagedRows;
      await _saveAndSay(
        container,
        messenger,
        l10n,
        installId,
        snapshot.title,
        fallback,
        cards,
        overflow: overflow,
      );
    } finally {
      guard.dispose();
      loader.dispose();
    }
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
    // Nothing more to follow: only a known larger total or extra cards cut
    // the list.
    overflow:
        saveCardsExceedCap(snapshot.cards, snapshot.tail) ||
        (snapshot.total ?? 0) > maxPagedRows,
  );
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
