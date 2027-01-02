import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/ui/leave_root_pages.dart';
import '../../../media/domain/track_id.dart';
import '../../../platform/state/file_manager_provider.dart';
import '../../../playback/state/playback_providers.dart';
import '../../domain/playlists/playlist_models.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/favorites_providers.dart';
import '../../state/folder_exclusion_providers.dart';
import '../browse/library_navigation.dart';
import '../membership/favorite_flows.dart';
import '../router_top_location.dart';
import '../add_to_playlist/add_to_playlist.dart';
import '../browse/play_actions.dart';
import 'menu_model.dart';

final _log = Logger('library.menu');

/// Executes the actions of a menu: playback, favourites, exclusion with
/// undo, copy, reveal, selection and navigation.
///
/// It holds the [ProviderContainer] and a [context] of the root navigator
/// (not the tile the menu was opened from), so a menu chosen after its tile
/// scrolled away or its page closed still works and its toast still shows.
/// Every call is awaited; a failure is logged and shown as a toast, never
/// swallowed.
class MenuActionRunner {
  MenuActionRunner(this._container, this._context, {this.beforeNavigate});

  final ProviderContainer _container;
  final BuildContext _context;

  /// Runs before any navigation (`GoAction`): the host closes what covers the
  /// page, such as the song info route the menu was opened over.
  final VoidCallback? beforeNavigate;

  /// `MenuAction.run` calls still running; [settled] waits for them.
  final List<Future<void>> _running = [];

  /// Completes when every tracked action started so far has finished.
  Future<void> settled() async {
    while (_running.isNotEmpty) {
      await Future.wait(List.of(_running));
    }
  }

  Future<void> _track(Future<void> action) async {
    _running.add(action);
    try {
      await action;
    } finally {
      _running.remove(action);
    }
  }

  AppLocalizations get _l10n => AppLocalizations.of(_context);

  void _go(BuildContext context, String location, String? extra) {
    // The page is already open (an artist's own page lists that artist in
    // "Go to artist"): the menu has closed, nothing more to do.
    if (routerTopLocation(context) == Uri.parse(location)) return;
    // A push: Back returns to the page the menu was opened from. Not awaited,
    // the future completes when that page is popped.
    try {
      unawaited(openLibraryPage<void>(context, location, extra: extra));
    } on Object catch (e) {
      // The error type only: a location (and some error texts) hold a
      // plugin's ids or names, which stay out of logs.
      _log.warning('opening a page failed: ${e.runtimeType}');
      if (context.mounted) {
        showAppSnackBar(
          context,
          AppLocalizations.of(context).libraryMenuLoadFailed,
        );
      }
    }
  }

  Future<void> _favorite(BuildContext host, List<TrackId> ids, bool on) async {
    if (!on) {
      await unfavoriteAndSay(host, ids, container: _container);
      return;
    }
    String? toast;
    if (ids.length > 1) {
      final snapshot = _container.read(favoriteTrackIdsProvider);
      final current = snapshot.asData?.value;
      if (!snapshot.isLoading && current != null) {
        final added = ids.toSet().difference(current).length;
        if (added > 0) toast = _l10n.playlistFavoritedAll(added, 0);
      }
    }
    if (!_context.mounted) return;
    await favoriteAndSay(
      host.mounted ? host : _context,
      ids,
      container: _container,
      fallbackToast: toast,
    );
  }

  Future<void> run(MenuAction action, {BuildContext? menu}) async {
    final host = menu != null && menu.mounted ? menu : _context;
    switch (action) {
      case GoAction(:final location, :final extra):
        navigateAfter(beforeNavigate, () => _go(_context, location, extra));
      case FavoriteAction(:final ids, :final on):
        await _track(_favorite(host, ids, on));
      case ExcludeAction(:final folder, :final folderKey, :final displayPath):
        final exclusions = _container.read(folderExclusionsProvider);
        final done = await _guard(
          'excluding $folderKey',
          _l10n.libraryMenuExcludeFailed,
          () => exclusions.exclude(folder, folderKey, displayPath: displayPath),
        );
        if (!done || !_context.mounted) return;
        // The undo holds the service and the key, not the page that is gone.
        showAppSnackBar(
          _context,
          _l10n.libraryMenuExcluded(
            folderKey.isEmpty ? folder.name : folderKey.split('/').last,
          ),
          actionLabel: _l10n.libraryMenuUndo,
          onAction: () => unawaited(
            _guard(
              'undoing the exclusion of $folderKey',
              _l10n.libraryMenuUndoFailed,
              () => exclusions.include(folder, folderKey),
            ),
          ),
        );
      case CopyAction(:final text):
        await _copyText(text);
      case RevealAction(:final path):
        final message = _l10n.libraryMenuRevealFailed;
        await _guard('revealing $path', message, () async {
          final result = await _container
              .read(fileManagerProvider)
              .reveal(path);
          result.fold((_) {}, (error) {
            _log.warning('file manager could not show $path: $error');
            if (_context.mounted) showAppSnackBar(_context, message);
          });
        });
      case SelectTrackAction(:final id, :final on):
        final selection = _container.read(librarySelectionProvider.notifier);
        if (on) {
          if (!selection.contains(id)) selection.toggle(id);
        } else {
          selection.remove(id);
        }
      case RunAction(:final run):
        // The caller's own code: use the menu while it stays open. It reports its
        // own failures; one that escapes is logged and toasted here.
        await _track(
          _guard(
            'running a menu action',
            _l10n.libraryActionFailed,
            () => run(host),
          ),
        );
      case RunOverAction():
        // Rows route through KMenuRow.onRunOver and headers through
        // onActionOver; only trailing actions still reach run() after the menu
        // has closed.
        await runOver(action);
      case AddToPlaylistAction(:final request):
        await _guard('adding to a playlist', _l10n.playlistAddFailed, () {
          return showAddToPlaylist(_context, request);
        });
      case PlayAction(:final ids, :final shuffle, :final context):
        if (ids.isEmpty) {
          if (_context.mounted) {
            showAppSnackBar(_context, _l10n.libraryNothingToPlay);
          }
          return;
        }
        // A newer request than any slow ▶ read still pending.
        // reuse-ok: play-request: begin only: a newer play supersedes older pending requests; this path plays without its own isNewest check
        _container.read(playRequestsProvider.notifier).begin();
        await _guard('starting playback', _l10n.libraryPlayFailed, () {
          return playIds(
            _container.read(playbackCommandsProvider),
            ids,
            context,
            shuffle: shuffle,
          );
        });
    }
  }

  /// Runs an action that opens over the open menu. True when it finished its
  /// job (the caller closes the menu); a failure is logged, toasted and false.
  /// A failure toast is drawn over [menu] when given.
  Future<bool> runOver(RunOverAction action, {BuildContext? menu}) async {
    try {
      return await action.run(_context);
    } on Object catch (e, s) {
      _log.warning('running a menu action failed', e, s);
      if (menu != null && menu.mounted) {
        KSheetToastHost.show(menu, _l10n.libraryActionFailed);
      } else if (_context.mounted) {
        showAppSnackBar(_context, _l10n.libraryActionFailed);
      }
      return false;
    }
  }

  /// Opens the add-to-playlist picker stacked over the open menu. True when
  /// the user added to playlists (so the menu closes too); false on cancel or
  /// failure (returning to the menu).
  Future<bool> runAddToPlaylistOver(AddToPlaylistRequest request) async {
    final invokingRoute = topRouteOf(
      Navigator.of(_context, rootNavigator: true),
    );
    try {
      return await showAddToPlaylist(
        _context,
        request,
        stacked: true,
        parentRoute: invokingRoute,
      );
    } on Object catch (e, s) {
      _fail('adding to a playlist', _l10n.playlistAddFailed, e, s);
      return false;
    }
  }

  /// "Play next" button of the menu footer.
  /// [note] is a further sentence for the "done" toast, as in [enqueue].
  Future<void> playNext(List<TrackId> ids, {String? note}) async {
    if (ids.isEmpty) return;
    final done = await _guard(
      'queueing next',
      _l10n.libraryMenuQueueFailed,
      () {
        return _container.read(playbackCommandsProvider).playNext(ids);
      },
    );
    if (done && _context.mounted) {
      _sayWith(_l10n.libraryMenuPlayingNext, note);
    }
  }

  /// "Add to queue" button of the menu footer.
  Future<void> enqueue(List<TrackId> ids, {String? note}) async {
    if (ids.isEmpty) return;
    final done = await _guard('queueing', _l10n.libraryMenuQueueFailed, () {
      return _container.read(playbackCommandsProvider).enqueue(ids);
    });
    if (done && _context.mounted) {
      _sayWith(_l10n.libraryMenuQueued, note);
    }
  }

  void _sayWith(String done, String? note) =>
      showAppSnackBar(_context, note == null ? done : '$done. $note');

  /// Copies [text] to the clipboard and shows the "Copied" snackbar.
  Future<void> _copyText(String text) async {
    await copyText(
      _context,
      text,
      done: _l10n.libraryMenuCopied,
      failed: _l10n.libraryMenuCopyFailed,
    );
  }

  /// Runs [body]; a failure is logged and shown as [message]. True when it
  /// finished.
  Future<bool> _guard(
    String what,
    String message,
    Future<void> Function() body,
  ) async {
    try {
      await body();
      return true;
    } on Object catch (e, s) {
      _fail(what, message, e, s);
      return false;
    }
  }

  void _fail(String what, String message, Object e, StackTrace s) {
    _log.warning('$what failed', e, s);
    if (_context.mounted) showAppSnackBar(_context, message);
  }
}
