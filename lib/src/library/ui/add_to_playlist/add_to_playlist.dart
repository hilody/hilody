import 'dart:async';

import 'package:flutter/services.dart'
    show HardwareKeyboard, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/playlists/playlist_models.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/browse/song_list_providers.dart';
import '../../state/membership/membership_providers.dart';
import '../../state/playlists/playlist_providers.dart';
import '../router_top_location.dart';
import 'add_to_playlist_confirm.dart';
import 'add_to_playlist_message.dart';
import 'add_to_playlist_model.dart';
import 'add_to_playlist_options.dart';

final _log = Logger('library.add_to_playlist');

/// Longest wait for any read or the write of the flow, so one stuck query
/// cannot leave the "add to playlist" action dead for the whole session.
const addToPlaylistLimit = Duration(seconds: 10);

/// Keys that press a button. Not the modifiers: Shift+click is a pointer.
final _activationKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.gameButtonA,
};

// Reset in `finally`. It would stay set only if the root navigator were
// disposed with the picker open (app teardown): do not add a timer for that.
bool _running = false;

/// Forgets a flow in progress. For tests that end with the picker open.
@visibleForTesting
void resetAddToPlaylistGuard() => _running = false;

/// Opens the "add to playlist" picker for [request], writes on Thêm and shows
/// the result toast. Ignored while another one is open.
///
/// Resolves to `true` when the user confirmed adding to at least one playlist
/// and the picker finished, and `false` on cancel, Back, swipe down, Esc,
/// scrim tap, or a load failure. When [stacked] is true (or [context] sits
/// inside an open mobile sheet), the picker opens stacked over the parent sheet.
Future<bool> showAddToPlaylist(
  BuildContext context,
  AddToPlaylistRequest request, {
  bool stacked = false,
  Route<dynamic>? parentRoute,
}) => runAddToPlaylist(
  context,
  request,
  stacked: stacked,
  parentRoute: parentRoute,
);

/// [showAddToPlaylist] with a shorter [limit] for tests.
@visibleForTesting
Future<bool> runAddToPlaylist(
  BuildContext context,
  AddToPlaylistRequest request, {
  Duration? limit,
  bool stacked = false,
  Route<dynamic>? parentRoute,
}) async {
  if (request.tracks.isEmpty || _running) return false;
  _running = true;
  // Read before the first await, while the key that asked is still down.
  // shortcut: a caller that awaits first (online cards, saved queues) can
  // miss a quick press; then nothing is focused, as before.
  final byKeyboard = HardwareKeyboard.instance.logicalKeysPressed.any(
    _activationKeys.contains,
  );
  try {
    return await _flow(
      context,
      request,
      limit ?? addToPlaylistLimit,
      stacked: stacked || kRouteIsSheet(context),
      parentRoute: parentRoute,
      byKeyboard: byKeyboard,
    );
  } on Object catch (e, s) {
    // The lookups before the first await or the summary after the picker
    // threw. Callers often drop the future, so nothing may escape.
    _log.severe('add to playlist failed', e, s);
    if (context.mounted) _notifyFailure(context);
    return false;
  } finally {
    _running = false;
  }
}

/// Shows the failure toast when [context] still has a messenger; a lookup
/// that fails here is logged, never rethrown.
void _notifyFailure(BuildContext context) {
  try {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    showAppSnackBarOn(
      messenger,
      AppLocalizations.of(context).playlistAddFailed,
    );
  } on Object catch (e, s) {
    _log.warning('could not show the failure toast', e, s);
  }
}

Future<bool> _flow(
  BuildContext context,
  AddToPlaylistRequest request,
  Duration limit, {
  required bool stacked,
  required bool byKeyboard,
  Route<dynamic>? parentRoute,
}) async {
  // Everything the flow needs after an await is taken now: the page that
  // asked (a menu, the queue sheet) may be gone by then. The messenger and
  // the dialog context belong to the root navigator, so the toast is not
  // trapped in a panel's own Scaffold.
  final navigator = Navigator.of(context, rootNavigator: true);
  final invokingRoute =
      parentRoute ??
      ModalRoute.of(context) ??
      (stacked ? topRouteOf(navigator) : null);
  final root = navigator.overlay?.context ?? navigator.context;
  final messenger = ScaffoldMessenger.of(navigator.context);
  final container = ProviderScope.containerOf(context, listen: false);
  final store = container.read(playlistStoreProvider);
  final l10n = AppLocalizations.of(context);
  final loadRows = container.read(trackRowLoaderProvider);

  final AddToPlaylistPickerContent content;
  try {
    // Read on every open: a count kept from an earlier open would be stale.
    final summaries = await store.watchSummaries().timeout(limit).first;
    final counts = await store.countExisting(request.tracks).timeout(limit);
    content = AddToPlaylistPickerContent(
      l10n: l10n,
      request: request,
      summaries: summaries,
      counts: counts,
      autofocusNew: byKeyboard,
    );
  } on Object catch (e, s) {
    _log.warning('loading playlists failed', e, s);
    showAppSnackBarOn(
      messenger,
      e is TimeoutException ? l10n.plAddTimedOut : l10n.playlistAddFailed,
    );
    return false;
  }

  final remoteOutsideLibrary = await _remoteOutsideLibrary(
    container,
    request.tracks,
    limit,
  );

  // Cancel the push if the invoking route left or is no longer on top while
  // playlists were loading (so Back never leaves an orphan stacked picker).
  if (!root.mounted) return false;
  if (invokingRoute != null &&
      (!invokingRoute.isActive || !invokingRoute.isCurrent)) {
    return false;
  }
  final step = AddConfirmStep(
    store: store,
    loadRows: loadRows,
    messenger: messenger,
    dialogContext: root,
    l10n: l10n,
    request: request,
    content: content,
    limit: limit,
  );
  final Set<String>? selected;
  try {
    selected = await showMultiSelectionPicker<String>(
      root,
      title: content.title,
      subtitle: content.subtitle,
      pinned: content.pinned,
      options: content.options,
      headerAction: content.headerAction,
      emptyNote: content.emptyNote,
      filter: content.filter,
      footerNote: content.footerNote,
      cancelLabel: content.cancelLabel,
      confirmLabel: content.confirmLabel,
      canConfirm: content.canConfirm,
      askDiscard: (dialogContext) => confirmAction(
        dialogContext,
        title: l10n.playlistDiscardTitle,
        confirmLabel: l10n.playlistDiscardConfirm,
        cancelLabel: l10n.playlistDiscardKeep,
        destructive: true,
      ),
      confirm: step.call,
      // `step` bounds each read and the write itself; a timeout here would
      // cut off the user's answer to the question.
      confirmTimeout: null,
      stacked: stacked,
    );
  } on Object catch (e, s) {
    _log.warning('add to playlist picker failed', e, s);
    showAppSnackBarOn(messenger, l10n.playlistAddFailed);
    return false;
  }
  final outcome = step.outcome;
  if (selected == null || outcome == null) return false;
  final summary = summarize(
    outcome.result,
    dropped: outcome.dropped,
    namesByUid: content.namesByUid,
    newNames: outcome.newNames,
  );
  final addedToLibrary =
      remoteOutsideLibrary.isNotEmpty &&
      summary.playlists == 1 &&
      !summary.failed &&
      !summary.nothingNew &&
      await _anyInLibrary(container, remoteOutsideLibrary, limit);
  final message = addToPlaylistMessage(
    l10n,
    summary,
    addedToLibrary: addedToLibrary,
  );
  final note = summary.failed ? null : request.note;
  showAppSnackBarOn(messenger, note == null ? message : '$message. $note');
  // Songs were added: the selection has done its job. Nothing added (all
  // already there, or every target gone) keeps it, so the user can pick
  // another playlist.
  if (request.fromSelection && !summary.failed && !summary.nothingNew) {
    _endSelection(container, request);
  }
  return true;
}

Future<Set<TrackId>> _remoteOutsideLibrary(
  ProviderContainer container,
  List<TrackId> tracks,
  Duration limit,
) async {
  try {
    final impact = await container
        .read(libraryMembershipProvider)
        .impactOf(tracks)
        .timeout(limit);
    return impact.remoteIds.difference(impact.remoteInLibrary);
  } on Object catch (e) {
    _log.warning(
      'reading library membership before add-to-playlist failed: ${e.runtimeType}',
    );
    return const {};
  }
}

Future<bool> _anyInLibrary(
  ProviderContainer container,
  Set<TrackId> candidates,
  Duration limit,
) async {
  try {
    final nowIn = await container
        .read(libraryMembershipProvider)
        .inLibraryOf(candidates)
        .timeout(limit);
    return nowIn.isNotEmpty;
  } on Object catch (e) {
    _log.warning(
      'checking library membership after add-to-playlist failed: ${e.runtimeType}',
    );
    return false;
  }
}

/// Clears the selection when every song still in it belongs to [request]: a
/// song that left the library meanwhile is gone from the selection, so it
/// does not count. A song the user added to the selection while the picker
/// was open is not part of what was added, and keeps it.
void _endSelection(ProviderContainer container, AddToPlaylistRequest request) {
  final current = container.read(librarySelectionProvider).ids;
  if (!request.tracks.toSet().containsAll(current)) return;
  container.read(librarySelectionProvider.notifier).clear();
}
