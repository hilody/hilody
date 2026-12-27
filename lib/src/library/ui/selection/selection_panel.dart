import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: appDatabaseProvider, passed on for the selected ids
import '../../../database/state/database_providers.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/ui/mini_card_drag.dart';
import '../../../playback/ui/mini_player_vertical.dart';
import '../../../playback/ui/spring_to_rest.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/browse/song_list_providers.dart';
import '../../state/browse/track_window.dart';
import '../../state/edit/track_edits_providers.dart';
import '../../domain/playlists/playlist_models.dart';
import '../add_to_playlist/add_to_playlist.dart';
import '../browse/library_labels.dart';
import '../browse/play_actions.dart';
import '../edit/tag_editor.dart';
import '../menus/open_menu.dart';
import '../songs/song_row_placeholder.dart';
import 'selection_back.dart';
import 'selection_row.dart';

/// The floating panel of the selected songs, in both shells' selection slot.
///
/// Top row: clear, `N songs` (and the length when open), then play all,
/// edit (dimmed when no song can be edited) and add to playlist, the selection's menu, select
/// all songs of the screen, and open / collapse. Open, it lists the selected
/// songs in play order, which can be dragged to reorder.
class SelectionPanel extends ConsumerWidget {
  const SelectionPanel({
    super.key,
    this.docked = false,
    this.aboveNowPlaying = false,
  });

  /// Passed on to [KSelectionPanel.docked].
  final bool docked;

  /// Passed on to [SelectionBackScope.aboveNowPlaying].
  final bool aboveNowPlaying;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final expanded = ref.watch(
      librarySelectionProvider.select((s) => s.expanded),
    );
    final count = ref.watch(
      librarySelectionProvider.select((s) => s.ids.length),
    );
    final extent = KMediaCard.extentOf(MediaQuery.textScalerOf(context));
    // Scrolling down folds the mobile dock: this becomes one thin line.
    final dock = docked ? KDockFold.maybeOf(context) : null;
    final compact = dock?.folded ?? false;
    Widget frame(Widget header) => KSelectionPanel(
      semanticLabel: l10n.libraryPanelLabel,
      docked: docked,
      compact: compact,
      expanded: expanded,
      bodyHeight: count * extent,
      header: header,
      body: expanded ? const _SelectedList() : null,
    );
    final header = _PanelHeader(onUnfold: compact ? dock!.unfold : null);
    // The mobile bars (dock, queue sheet) also go with a swipe down.
    var panel = docked || aboveNowPlaying
        ? _SwipeDown(header: header, builder: frame)
        : frame(header);
    // The thin line keeps the room of the whole row, so the page never moves.
    if (docked) {
      // The floor stays while the panel grows back from the thin line.
      panel = ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: KSelectionPanel.headerHeight,
          maxHeight: compact ? KSelectionPanel.headerHeight : double.infinity,
        ),
        child: Align(
          heightFactor: 1,
          alignment: Alignment.bottomCenter,
          child: panel,
        ),
      );
    }
    return SelectionBackScope(aboveNowPlaying: aboveNowPlaying, child: panel);
  }
}

/// A drag down that starts on the button row moves the panel with the finger,
/// with the numbers of the mini player's swipe to stop. Past them, an open
/// list closes; a single row leaves and nothing is selected any more, with
/// Undo. Up and sideways do nothing, but are still taken from the sheet below.
class _SwipeDown extends ConsumerStatefulWidget {
  const _SwipeDown({required this.header, required this.builder});

  final Widget header;

  /// The panel around [header] once it takes the drag.
  final Widget Function(Widget header) builder;

  @override
  ConsumerState<_SwipeDown> createState() => _SwipeDownState();
}

class _SwipeDownState extends ConsumerState<_SwipeDown>
    with SingleTickerProviderStateMixin {
  late final _y = AnimationController.unbounded(vsync: this);
  bool _leaving = false;

  /// Whether the list was open when the drag turned downwards: it decides the
  /// fade and what the release does, also if the list closes meanwhile.
  bool _open = false;

  @override
  void dispose() {
    _y.dispose();
    super.dispose();
  }

  void _back() => unawaited(animateSpringTo(context, _y, 0, KSpring.snappy));

  /// As on the mini player, the first 10 dp decide the direction.
  MiniDragLock? _lock;

  void _end(Offset total, Offset velocity) {
    if (_lock != MiniDragLock.down) return;
    if (total.dy <= miniDropDistance && velocity.dy <= miniDropFling) {
      return _back();
    }
    if (_open) {
      _back();
      ref.read(librarySelectionProvider.notifier).setExpanded(false);
    } else {
      unawaited(_clear());
    }
  }

  /// Clears once the row is out of sight, so the dock keeps its height until
  /// then. The spring aims past that point: its slow end is never waited for.
  Future<void> _clear() async {
    final ids = ref.read(librarySelectionProvider).ids;
    if (!MediaQuery.disableAnimationsOf(context)) {
      setState(() => _leaving = true);
      final gone = Completer<void>();
      void check() {
        if (_y.value >= miniFadeDistance && !gone.isCompleted) gone.complete();
      }

      _y.addListener(check);
      unawaited(
        animateSpringTo(context, _y, miniFadeDistance * 2, KSpring.snappy),
      );
      check();
      await gone.future;
      if (!mounted) return;
      _y
        ..removeListener(check)
        ..stop();
    }
    // Another song was picked while the row was leaving: it stays.
    if (!identical(ref.read(librarySelectionProvider).ids, ids)) {
      setState(() => _leaving = false);
      return _back();
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final selection = ref.read(librarySelectionProvider.notifier);
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    selection.clear();
    final replaced = Completer<void>();
    ProviderSubscription<bool>? picked;
    final bar = showAppSnackBarOn(
      messenger,
      l10n.librarySelectionCleared(ids.length),
      actionLabel: l10n.libraryMenuUndo,
      until: replaced.future,
      onAction: () {
        // A pick made in the same frame as the tap is not replaced.
        if (container.read(hasSelectionProvider)) return;
        picked?.close();
        selection.selectAll(ids);
      },
    );
    if (bar == null) return;
    // A new pick ends the offer, on screen or still waiting for its turn.
    picked = container.listen(hasSelectionProvider, (_, has) {
      if (!has) return;
      picked?.close();
      replaced.complete();
    });
    unawaited(bar.closed.then((_) => picked?.close()));
  }

  @override
  Widget build(BuildContext context) {
    final panel = widget.builder(
      RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          MiniCardDragRecognizer:
              GestureRecognizerFactoryWithHandlers<MiniCardDragRecognizer>(
                () => MiniCardDragRecognizer(
                  debugOwner: this,
                  declines: (_) => false,
                ),
                (recognizer) => recognizer
                  ..onLock = (lock) {
                    // A row on its way out takes no new gesture.
                    _lock = _leaving ? null : lock;
                    if (_lock != MiniDragLock.down) return;
                    _open = ref.read(librarySelectionProvider).expanded;
                    _y.stop();
                  }
                  ..onUpdate = (total) {
                    if (_lock != MiniDragLock.down ||
                        MediaQuery.disableAnimationsOf(context)) {
                      return;
                    }
                    _y.value = math.max(0, total.dy);
                  }
                  ..onEnd = _end
                  ..onCancel = () {
                    if (_lock == MiniDragLock.down) _back();
                  },
              ),
        },
        child: widget.header,
      ),
    );
    return AnimatedBuilder(
      animation: _y,
      child: IgnorePointer(ignoring: _leaving, child: panel),
      builder: (context, child) => Transform.translate(
        offset: Offset(0, _y.value),
        child: Opacity(
          opacity: _open
              ? 1
              : (1 - _y.value / miniFadeDistance).clamp(0.0, 1.0),
          child: child,
        ),
      ),
    );
  }
}

class _PanelHeader extends ConsumerWidget {
  const _PanelHeader({this.onUnfold});

  /// Set on the thin line of a folded dock: only clear, the count, play and
  /// the menu are left, and a tap on the count calls it.
  final VoidCallback? onUnfold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final selection = ref.read(librarySelectionProvider.notifier);
    final expanded = ref.watch(
      librarySelectionProvider.select((s) => s.expanded),
    );
    final count = ref.watch(
      librarySelectionProvider.select((s) => s.ids.length),
    );
    // Also watched while collapsed: it is what drops tracks that vanished.
    final duration = ref.watch(selectionSummaryProvider).value?.durationMs;
    final canSelectAll = ref.watch(
      activeTrackListProvider.select((ids) => ids != null && ids.isNotEmpty),
    );
    // While it is read the screen itself still says why nothing opens.
    final editable = ref.watch(selectionEditableProvider).value ?? true;
    final thin = onUnfold != null;
    return SizedBox(
      height: thin
          ? KSelectionPanel.compactHeight
          : KSelectionPanel.headerHeight,
      child: Row(
        children: [
          _Button(
            icon: KIcons.cancel,
            tooltip: l10n.libraryPanelClear,
            onPressed: selection.clear,
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onUnfold,
              // The head is a fixed 56 dp (the buttons need it), so its two
              // text lines stop growing at 140 %: 36 dp of text x 1.4 fits.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.4,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Shrinks before it is cut: large text on a narrow phone.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        l10n.librarySongCount(count),
                        maxLines: 1,
                        style: textTheme.titleSmall,
                      ),
                    ),
                    if (expanded && duration != null)
                      Text(
                        formatTotalDuration(l10n, duration),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          _Button(
            icon: KIcons.playCircle,
            tooltip: l10n.libraryPanelPlayAll,
            onPressed: () => _playAll(ref, context, l10n),
          ),
          if (!thin) ...[
            _Button(
              icon: KIcons.edit,
              tooltip: editable
                  ? l10n.libraryPanelEdit
                  : '${l10n.libraryPanelEdit} · ${l10n.tagEditNothing}',
              // In the order picked; the selection stays.
              onPressed: editable
                  ? () => unawaited(
                      openTagEditor(
                        context,
                        trackIds: ref.read(librarySelectionProvider).ids,
                      ),
                    )
                  : null,
            ),
            _Button(
              icon: KIcons.playlistAdd,
              tooltip: l10n.libraryPanelAddToPlaylist,
              onPressed: () => unawaited(
                showAddToPlaylist(
                  context,
                  AddToPlaylistRequest(
                    tracks: ref.read(librarySelectionProvider).ids,
                    sourceLabel: '',
                    fromSelection: true,
                  ),
                ),
              ),
            ),
          ],
          ViaKeyboardTracker(
            // Its place changes as the line grows under a finger.
            key: const ValueKey('more'),
            builder: (context, viaKeyboard) => _Button(
              // reuse-ok: more-button: the selection bar's own button shape
              icon: KIcons.moreVert,
              tooltip: l10n.libraryPanelMore,
              onPressed: () =>
                  openSelectionMenu(context, viaKeyboard: viaKeyboard()),
            ),
          ),
          if (!thin) ...[
            _Button(
              icon: KIcons.selectAll,
              tooltip: l10n.libraryPanelSelectAll,
              onPressed: canSelectAll
                  ? () => selection.addRange(
                      ref.read(activeTrackListProvider) ?? const [],
                    )
                  : null,
            ),
            _Button(
              icon: expanded ? KIcons.collapse : KIcons.expand,
              tooltip: expanded
                  ? l10n.libraryPanelCollapse
                  : l10n.libraryPanelExpand,
              onPressed: () => selection.setExpanded(!expanded),
            ),
          ],
        ],
      ),
    );
  }

  /// Replaces the queue with the selection, in the order of the panel. The
  /// selection stays. Tracks that are no longer in the library are dropped
  /// first (from the selection too), so they are never played.
  Future<void> _playAll(
    WidgetRef ref,
    BuildContext context,
    AppLocalizations l10n,
  ) async {
    final selection = ref.read(librarySelectionProvider.notifier);
    var ids = ref.read(librarySelectionProvider).ids;
    try {
      final measured = await ref.read(selectionDurationReaderProvider)(
        ref.read(appDatabaseProvider),
        ids,
      );
      if (measured.absent.isNotEmpty) {
        selection.removeAll(measured.absent);
        final gone = measured.absent.toSet();
        ids = [
          for (final id in ids)
            if (!gone.contains(id)) id,
        ];
      }
    } on Object catch (e, s) {
      Logger('library.selection')
          .warning('checking the selection failed', e, s);
    }
    if (!context.mounted) return;
    if (ids.isEmpty) {
      showAppSnackBar(context, l10n.librarySelectionGone);
      return;
    }
    await playAll(
      ref,
      context,
      ids,
      PlayContext(
        PlayContextKind.selection,
        label: l10n.librarySongCount(ids.length),
      ),
    );
  }
}

/// An icon button of the top row: a small icon with side padding 8 so seven
/// fit beside the count on a phone, 44 dp tall inside the 56 dp header.
class _Button extends StatelessWidget {
  const _Button({required this.icon, required this.tooltip, this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => KIconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: icon,
    size: KIconSize.sm,
    padding: const EdgeInsets.symmetric(
      horizontal: KSpace.x2,
      vertical: KSpace.x3,
    ),
  );
}

/// The selected songs as a reorderable list. Exists only while the panel is
/// open: its rows come from a [TrackWindow] over the selection ids, a page at
/// a time, so a selection of thousands loads only the rows in view.
class _SelectedList extends ConsumerStatefulWidget {
  const _SelectedList();

  @override
  ConsumerState<_SelectedList> createState() => _SelectedListState();
}

class _SelectedListState extends ConsumerState<_SelectedList> {
  late final TrackWindow _window = TrackWindow(
    load: (ids) => ref.read(trackRowLoaderProvider)(ids),
    onChanged: () {
      if (mounted) setState(() {});
    },
  );
  final ScrollController _scroll = ScrollController();
  List<TrackId>? _fed;

  /// Songs swiped away whose slide-out still plays. A row remounted meanwhile
  /// (its index moved) starts over, so the list builds these rows hidden.
  final Set<TrackId> _leaving = {};
  int _first = 1 << 30;
  int _last = -1;
  double _extent = 1;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _window.dispose();
    super.dispose();
  }

  /// A scroll builds rows without rebuilding this state, so the rows now in
  /// view (fixed height, two spare rows each side) are reported from the
  /// scroll position.
  void _onScroll() {
    if (!_scroll.hasClients || _extent <= 0) return;
    final position = _scroll.position;
    if (!position.hasViewportDimension) return;
    final first = (position.pixels / _extent).floor() - 2;
    final last =
        ((position.pixels + position.viewportDimension) / _extent).ceil() + 2;
    _window.viewport(math.max(first, 0), last);
  }

  /// Drops [id] from the selection once the slide-out has played, so the row
  /// does not vanish mid-slide, even if the panel closes meanwhile (the
  /// notifier outlives the panel). A song already deselected meanwhile stays
  /// deselected (`remove`, never a toggle).
  Future<bool> _deselect(TrackId id) async {
    final selection = ref.read(librarySelectionProvider.notifier);
    setState(() => _leaving.add(id));
    await Future<void>.delayed(KMotion.fast);
    selection.remove(id);
    _leaving.remove(id);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final ids = ref.watch(librarySelectionProvider.select((s) => s.ids));
    if (!identical(ids, _fed)) {
      _fed = ids;
      _window.setIds(ids);
    }
    // A rescan renamed a song or its artist while the selection stayed.
    ref.listen(songRowsRevisionProvider, (_, next) {
      if (next.hasValue) _window.invalidate();
    });
    final extent = KMediaCard.extentOf(MediaQuery.textScalerOf(context));
    _extent = extent;
    _first = 1 << 30;
    _last = -1;
    // The rows built this frame are the range the window reads.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _last >= 0) _window.viewport(_first, _last);
    });
    final sideInset = FormFactor.of(context) == FormFactor.desktop
        ? KSpace.x2
        : 0.0;
    return ReorderableListView.builder(
      scrollController: _scroll,
      buildDefaultDragHandles: false,
      itemExtent: extent,
      // Flat rows (mobile) pad themselves; desktop cards sit inside a small
      // inset.
      padding: EdgeInsets.fromLTRB(sideInset, 0, sideInset, KSpace.x2),
      itemCount: ids.length,
      proxyDecorator: (child, _, _) => kRowLift(
        context,
        child,
        radius: FormFactor.of(context) == FormFactor.desktop
            ? KRadius.md
            : BorderRadius.zero,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
      // `to` is already the index after the moved row left its place.
      onReorderItem: (from, to) =>
          ref.read(librarySelectionProvider.notifier).reorder(from, to),
      itemBuilder: (context, i) {
        _first = math.min(_first, i);
        _last = math.max(_last, i);
        final info = _window.rowAt(i);
        final hidden = _leaving.contains(ids[i]);
        return IgnorePointer(
          key: ValueKey(ids[i]),
          ignoring: hidden,
          child: AnimatedOpacity(
            opacity: hidden ? 0 : 1,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : KMotion.fast,
            child: info != null
                ? KSwipeActions.remove(
                    label: AppLocalizations.of(context).libraryMenuDeselect,
                    onRemove: () => _deselect(ids[i]),
                    child: SelectedSongRow(info: info, index: i),
                  )
                : _window.isFailed(i)
                ? SongRowFailed(
                    extent: extent,
                    filled: false,
                    onRetry: _window.invalidate,
                  )
                : const SongRowPlaceholder(filled: false),
          ),
        );
      },
    );
  }
}
