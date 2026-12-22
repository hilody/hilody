import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/state/browse/selection_providers.dart';
import '../../../library/ui/selection/selection_bar.dart';
import '../../../library/ui/songs/song_tile.dart';
import '../../../playback/ui/queue/queue_actions.dart';
import '../../../playback/ui/queue/queue_header.dart';
import '../../../playback/ui/queue/queue_list.dart';
import '../../../playback/ui/queue/queue_row_hooks.dart';
import '../state/queue_selection.dart';
import 'now_playing_playlist_actions.dart';
import 'queue_host.dart';
import 'queue_row_menu.dart';

/// The queue content for one host: head with counts, the list, and the
/// actions (centred floating pill over the mobile sheet list, head row on the
/// desktop panel).
///
/// The row menu and the ♥ come from here, not from `playback/`, because they
/// reach into the library. Rows join the app-wide selection through
/// [QueueRowSelection]. On the sheet host the selection panel replaces the
/// floating action pill while anything is selected; on the desktop panel it
/// does not (the shell hides its own panel under Now Playing).
class QueuePanel extends ConsumerWidget {
  const QueuePanel({
    super.key,
    required this.host,
    this.onEmptied,
    this.onClose,
    this.beforeNavigate,
    this.headWrapper,
  });

  final QueueHost host;

  /// The last entry was removed: the host closes.
  final VoidCallback? onEmptied;

  /// Mobile: the ⌄ button in the head.
  final VoidCallback? onClose;

  /// A row menu navigates to the library: close what covers it first.
  final VoidCallback? beforeNavigate;

  /// Mobile: wraps the head, so the sheet can make it a drag handle.
  final Widget Function(Widget head)? headWrapper;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sheet = host == QueueHost.sheet;
    final selecting = sheet && ref.watch(hasSelectionProvider);
    final bottomPadding = sheet
        ? MediaQuery.viewPaddingOf(context).bottom
        : 0.0;
    final queueSelection = ref.read(queueSelectionProvider.notifier);
    final list = QueueList(
      bottomInset: selecting
          ? _sheetPanelInset(context) + bottomPadding
          : bottomPadding,
      selection: QueueRowSelection(
        isSelected: (id) => isSelectedProvider(id),
        selecting: hasSelectionProvider,
        onSelect: (item, {range = false}) =>
            range ? queueSelection.rangeTo(item) : queueSelection.toggle(item),
      ),
      size: sheet ? QueueRowSize.mobile : QueueRowSize.desktop,
      favorite: (context, item) => SongFavoriteButton(trackId: item.trackId),
      onEmptied: onEmptied,
      menu: (ctx, item, info, at, {viaKeyboard = false}) => openQueueRowMenu(
        ctx,
        item,
        info,
        host: host,
        beforeNavigate: beforeNavigate,
        onEmptied: onEmptied,
        viaKeyboard: viaKeyboard,
      ),
    );
    void save() => saveQueueToPlaylist(context, ref);
    final body = Column(
      children: [
        if (sheet)
          headWrapper?.call(
                _SheetHead(
                  onClose: onClose,
                  onSelectMany: queueSelection.selectCurrent,
                  onSave: save,
                ),
              ) ??
              _SheetHead(
                onClose: onClose,
                onSelectMany: queueSelection.selectCurrent,
                onSave: save,
              )
        else
          _PanelHead(onSelectMany: queueSelection.selectCurrent, onSave: save),
        Expanded(
          child: sheet
              ? Stack(
                  children: [
                    list,
                    if (selecting)
                      _FloatingBar(bottomPadding: bottomPadding)
                    else
                      _FloatingActions(bottomPadding: bottomPadding),
                  ],
                )
              : list,
        ),
      ],
    );
    if (!sheet) {
      // Its own Scaffold: toasts raised here show inside the panel.
      return Scaffold(backgroundColor: Colors.transparent, body: body);
    }
    // Its own Scaffold: toasts raised here show inside the panel, lifted above
    // the floating pill (or selection panel) so they never cover it. Restoring
    // the parent SnackBarTheme on `body` keeps modals opened from the sheet on
    // the app theme.
    final parentSnackBar = SnackBarTheme.of(context);
    final toastBottom =
        (selecting ? _sheetPanelInset(context) : _pillInset) + KSpace.x2;
    return SnackBarTheme(
      data: parentSnackBar.copyWith(
        insetPadding: EdgeInsets.fromLTRB(15, 5, 15, toastBottom),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SnackBarTheme(data: parentSnackBar, child: body),
      ),
    );
  }
}

/// Distance of the panel from the sheet bottom (the panel has no margin of its
/// own: the sheet gives it the sides and this gap).
const double _barPadding = KSpace.x1;
const double _barGap = KSpace.x2;

/// Pill bottom margin plus its 48 dp height (24 dp icon + 12 dp padding each
/// side).
const double _pillInset = KSpace.x4 + KLayout.minTarget;

/// Room the list leaves at its end for the collapsed selection panel and its
/// gaps. An expanded panel may cover the last rows: they cannot scroll above
/// it (accepted; the panel collapses with one tap).
double _sheetPanelInset(BuildContext context) =>
    KSelectionPanel.heightFor(context, expanded: false, bodyHeight: 0) +
    _barGap +
    _barPadding;

/// Floating action pill centred over the bottom of the mobile queue list.
class _FloatingActions extends StatelessWidget {
  const _FloatingActions({required this.bottomPadding});

  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: KSpace.x4 + bottomPadding,
      child: const Center(
        child: KFloatingBlock(
          borderRadius: KRadius.full,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: KSpace.x1),
            child: QueueActions(
              menuUp: true,
              includeSave: false,
              buttonPadding: EdgeInsets.all(12),
            ),
          ),
        ),
      ),
    );
  }
}

/// The selection panel floating at the bottom of the list area.
class _FloatingBar extends StatelessWidget {
  const _FloatingBar({required this.bottomPadding});

  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    return Positioned(
      left: mobile ? KSpace.x2 : 0,
      right: mobile ? KSpace.x2 : 0,
      bottom: _barGap + (mobile ? _barPadding : 0) + bottomPadding,
      child: const LibrarySelectionBar(aboveNowPlaying: true),
    );
  }
}

class _SheetHead extends StatelessWidget {
  const _SheetHead({
    required this.onClose,
    required this.onSelectMany,
    required this.onSave,
  });

  final VoidCallback? onClose;
  final VoidCallback onSelectMany;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(
        left: KSpace.x4,
        right: KLayout.mobileHeaderEdge,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.playbackNavQueue,
                  style: pickerTitleStyle(Theme.of(context).textTheme),
                ),
                const QueueCounts(mobile: true),
              ],
            ),
          ),
          QueueSaveButton(onSave: onSave),
          QueueMoreMenu(onSelectMany: onSelectMany),
          KIconButton(
            icon: KIcons.collapse,
            tooltip: l10n.playbackMinimize,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

/// Counts on the left, actions on the right, under the panel's own header.
class _PanelHead extends StatelessWidget {
  const _PanelHead({required this.onSelectMany, required this.onSave});

  final VoidCallback onSelectMany;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    // Light buttons (icon + 8 dp each side) with 8 dp between them; the count
    // line takes the rest of the 420 dp and shows in full in its tooltip.
    return Padding(
      padding: const EdgeInsets.only(left: KSpace.x4, right: KSpace.x2),
      child: SizedBox(
        height: KLayout.minTarget,
        child: Row(
          children: [
            const Expanded(child: QueueCounts(mobile: false)),
            QueueActions(gap: KSpace.x2, onSave: onSave),
            const VerticalDivider(width: KSpace.x2, indent: 12, endIndent: 12),
            QueueMoreMenu(onSelectMany: onSelectMany),
          ],
        ),
      ),
    );
  }
}
