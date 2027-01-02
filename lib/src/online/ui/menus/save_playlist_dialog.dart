import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/paging/card_page_merge.dart' show maxPagedRows;
import '../../state/actions/save_all_loader.dart';
import '../../state/match/match_all.dart';

/// Opens the dialog of a paged save and starts [loader]. It completes when
/// the dialog is gone; read [SaveAllLoader.state] and [SaveAllLoader.cancelled]
/// then: the save goes on only when the state is [SaveDone] and the loader
/// was not cancelled. Huỷ, Esc, Back and the scrim cancel the loader; so does
/// closing after a failure.
Future<void> showSavePlaylistDialog(
  BuildContext context, {
  required SaveAllLoader loader,
  required String name,
  required String sourceName,
  required int? total,
  bool forLibrary = false,
}) => showKDialog<void>(
  context,
  builder: (_) => SavePlaylistDialog(
    loader: loader,
    name: name,
    sourceName: sourceName,
    total: total,
    forLibrary: forLibrary,
  ),
);

/// The body of the paged-save dialog: what it says, a progress bar and the
/// buttons of the state the loader is in.
class SavePlaylistDialog extends StatefulWidget {
  const SavePlaylistDialog({
    super.key,
    required this.loader,
    required this.name,
    required this.sourceName,
    required this.total,
    this.forLibrary = false,
  });

  final SaveAllLoader loader;
  final String name;
  final String sourceName;

  /// How many songs the page says it has; null when it does not say.
  final int? total;

  /// True when loading pages to add to the library instead of creating a
  /// playlist copy.
  final bool forLibrary;

  @override
  State<SavePlaylistDialog> createState() => _SavePlaylistDialogState();
}

class _SavePlaylistDialogState extends State<SavePlaylistDialog>
    with KModalCloseOnce {
  SaveAllLoader get _loader => widget.loader;

  @override
  void initState() {
    super.initState();
    _loader.state.addListener(_onState);
    unawaited(_loader.start());
  }

  @override
  void dispose() {
    _loader.state.removeListener(_onState);
    // Closed by Esc, Back or the scrim, not by this dialog: nothing is saved.
    // A failure stays a failure: the caller says "nothing saved" for it.
    if (!closing && _loader.state.value is! SaveFailed) _loader.cancel();
    super.dispose();
  }

  /// A finished load closes the dialog once; the caller saves.
  void _onState() {
    if (_loader.state.value is SaveDone) requestModalClose();
  }

  void _cancel() {
    _loader.cancel();
    requestModalClose();
  }

  /// Closing after a failure keeps nothing; the caller says so.
  void _closeAfterError() => requestModalClose();

  /// Songs the bar counts to: the page's total, never more than the cap.
  int? get _target {
    final t = widget.total;
    return t == null ? null : (t > maxPagedRows ? maxPagedRows : t);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<SaveLoad>(
      valueListenable: _loader.state,
      builder: (context, state, _) {
        final failure = state is SaveFailed ? state.failure : null;
        final count = switch (state) {
          SaveLoading(:final count) => count,
          SaveFailed(:final count) => count,
          SaveDone(:final cards) => cards.length,
          SaveCancelled() => 0,
        };
        final target = _target;
        final shown = target == null || count <= target ? count : target;
        final text = failure != null
            ? (target == null
                  ? l10n.onlineSaveStoppedUnknown(shown)
                  : l10n.onlineSaveStopped(shown, target))
            : (target == null
                  ? l10n.onlineSaveProgressUnknown(shown)
                  : l10n.onlineSaveProgress(shown, target));
        final total = widget.total;
        return KFormDialog(
          title: widget.forLibrary
              ? l10n.libraryMenuAddToLibrary
              : l10n.onlineSaveAsNewPlaylist,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: KSpace.x3,
            children: [
              if (failure == null)
                Text(
                  widget.forLibrary
                      ? l10n.onlineAddToLibraryBody(
                          widget.name,
                          widget.sourceName,
                        )
                      : l10n.onlineSaveBody(widget.name, widget.sourceName),
                )
              else
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _failureText(l10n, failure),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              if (total != null && total > maxPagedRows)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: KSpace.x2,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: KSpace.x1),
                      child: Icon(KIcons.info, size: KIconSize.xs),
                    ),
                    Expanded(
                      child: Text(
                        widget.forLibrary
                            ? l10n.onlineAddToLibraryCap(total, maxPagedRows)
                            : l10n.onlineSaveCap(total, maxPagedRows),
                      ),
                    ),
                  ],
                ),
              KProgressBar(
                value: target == null
                    ? null
                    : shown / (target == 0 ? 1 : target),
                error: failure != null,
                semanticLabel: l10n.onlineSaveBarLabel,
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          actions: failure == null
              ? [
                  TextButton(
                    onPressed: _cancel,
                    child: Text(l10n.onlineSaveCancel),
                  ),
                ]
              : [
                  TextButton(
                    onPressed: _closeAfterError,
                    child: Text(l10n.onlineSaveClose),
                  ),
                  FilledButton(
                    onPressed: () => unawaited(_loader.retry()),
                    child: Text(l10n.onlineRetry),
                  ),
                ],
        );
      },
    );
  }

  String _failureText(AppLocalizations l10n, OnlineFailure failure) =>
      switch (failure.kind) {
        OnlineFailureKind.rateLimited || OnlineFailureKind.paused =>
          widget.forLibrary
              ? l10n.onlineAddToLibraryRateLimited(widget.sourceName)
              : l10n.onlineSaveRateLimited(widget.sourceName),
        _ =>
          widget.forLibrary
              ? l10n.onlineAddToLibraryFailed(widget.sourceName)
              : l10n.onlineSaveFailed(widget.sourceName),
      };
}

/// Opens the progress of [match] and starts it. It completes when the dialog
/// is gone. Huỷ, Esc, Back and the scrim cancel the run.
Future<void> showMatchAllDialog(
  BuildContext context, {
  required MatchAll match,
  required String title,
  required String name,
}) => showKDialog<void>(
  context,
  builder: (_) => _MatchAllDialog(match: match, title: title, name: name),
);

class _MatchAllDialog extends StatefulWidget {
  const _MatchAllDialog({
    required this.match,
    required this.title,
    required this.name,
  });

  final MatchAll match;
  final String title;

  /// The album or playlist whose songs are looked up.
  final String name;

  @override
  State<_MatchAllDialog> createState() => _MatchAllDialogState();
}

class _MatchAllDialogState extends State<_MatchAllDialog> with KModalCloseOnce {
  MatchAll get _match => widget.match;

  @override
  void initState() {
    super.initState();
    _match.state.addListener(_onState);
    unawaited(_match.start());
  }

  @override
  void dispose() {
    _match.state.removeListener(_onState);
    if (!closing && _match.state.value is! MatchAllFailed) _match.cancel();
    super.dispose();
  }

  void _onState() {
    if (_match.state.value is MatchAllDone) requestModalClose();
  }

  void _cancel() {
    _match.cancel();
    requestModalClose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final total = _match.songs.length;
    return ValueListenableBuilder<MatchAllState>(
      valueListenable: _match.state,
      builder: (context, state, _) {
        final failed = state is MatchAllFailed;
        // A screen reader hears every tenth song, not each one.
        final heard = state.done == total ? total : state.done ~/ 10 * 10;
        return KFormDialog(
          title: widget.title,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: KSpace.x3,
            children: [
              if (state case MatchAllFailed(:final reason))
                Semantics(
                  liveRegion: true,
                  child: Text(switch (reason) {
                    MatchAllStop.offline => l10n.onlineOfflineTitle,
                    MatchAllStop.limited => l10n.onlineMatchResting,
                    MatchAllStop.broken => l10n.onlineMatchSourceError,
                    MatchAllStop.unread => l10n.onlineMatchSourcesUnread,
                  }, style: TextStyle(color: scheme.error)),
                )
              else
                Text(l10n.onlineMatchBody(widget.name)),
              if (state case MatchAllRunning(:final waitMinutes?))
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(l10n.onlineMatchWaiting(waitMinutes)),
                ),
              KProgressBar(
                value: state.done / total,
                error: failed,
                semanticLabel: l10n.onlineMatchBarLabel,
              ),
              Semantics(
                container: true,
                liveRegion: true,
                label: l10n.onlineMatchProgress(heard, total),
                child: ExcludeSemantics(
                  child: Text(
                    l10n.onlineMatchProgress(state.done, total),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ),
            ],
          ),
          actions: failed
              ? [
                  TextButton(
                    onPressed: requestModalClose,
                    child: Text(l10n.onlineSaveClose),
                  ),
                  FilledButton(
                    onPressed: () => unawaited(_match.start()),
                    child: Text(l10n.onlineRetry),
                  ),
                ]
              : [
                  TextButton(
                    onPressed: _cancel,
                    child: Text(l10n.onlineSaveCancel),
                  ),
                ],
        );
      },
    );
  }
}
