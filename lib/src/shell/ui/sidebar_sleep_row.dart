import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/state/sleep_estimates.dart';
import '../../playback/state/sleep_timer_provider.dart';
import '../../playback/ui/sleep_timer/sleep_timer_return_focus.dart';
import '../../playback/ui/sleep_timer/sleep_timer_texts.dart';
import 'sidebar_list.dart';

/// The sidebar's sleep timer row: opens the timer's sheet (phones) or dialog
/// (from 600 wide). Off: the timer icon and the name. Running: the filled icon
/// with a dot and the short value (`23:41`, `3 bài`, `7 bài`, `Album`) at the
/// end of the row, `primary`, or dimmed while the count is held. Without a song
/// and without a timer the row is dimmed and does nothing; a timer that runs
/// without a song can still be opened, to turn it off.
///
/// This is the only part of the sidebar that follows the clock, and it sits in
/// its own repaint boundary. What the screen reader says changes by the minute,
/// not by the second.
class SidebarSleepRow extends ConsumerStatefulWidget {
  const SidebarSleepRow({
    super.key,
    required this.expanded,
    required this.leadingInset,
    this.keepsFocus = true,
    this.fallbackFocus,
    this.beforeOpen,
  });

  final bool expanded;
  final double leadingInset;

  /// The row owns the focus the dialog hands back (desktop). False when the
  /// row is about to leave the tree with the sidebar (mobile): focus then goes
  /// to [fallbackFocus] only.
  final bool keepsFocus;

  /// Where focus goes when the row cannot take it back (dimmed because the
  /// song went, or gone). Asked when the row is pressed.
  final ValueGetter<FocusNode?>? fallbackFocus;

  /// Runs in the same tap, right before the sheet opens (the mobile sidebar
  /// closes here). It must not wait: the sheet opens in the same tap.
  final VoidCallback? beforeOpen;

  @override
  ConsumerState<SidebarSleepRow> createState() => _SidebarSleepRowState();
}

class _SidebarSleepRowState extends ConsumerState<SidebarSleepRow> {
  final _focus = SleepEntryFocus(debugLabel: 'sidebar sleep row');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _open() {
    _focus.fallback = widget.fallbackFocus?.call();
    widget.beforeOpen?.call();
    // No await between closing the sidebar and opening the sheet.
    _focus.open(context, openSleepTimerModal);
  }

  @override
  Widget build(BuildContext context) {
    final hasTrack = ref.watch(hasCurrentTrackProvider);
    final s = ref.watch(sleepTimerProvider);
    final queue = ref.watch(queueEndShortProvider);
    final texts = SleepTimerTexts.of(context);
    final l10n = AppLocalizations.of(context);
    final enabled = hasTrack || s.active;
    final String name = l10n.playbackSleepTimer;
    final String tooltip;
    if (!enabled) {
      tooltip = l10n.appSidebarSleepNoTrack;
    } else if (!widget.expanded) {
      tooltip = texts.entryLabel(s, queue: queue);
    } else {
      tooltip = '';
    }
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(bottom: KSpace.x1),
        child: SidebarTip(
          message: tooltip,
          child: KNavRow(
            icon: KIcons.sleepTimer,
            selectedIcon: KIcons.sleepTimer,
            label: name,
            selected: false,
            expanded: widget.expanded,
            leadingInset: widget.leadingInset,
            focusNode: widget.keepsFocus ? _focus.node : null,
            glyph: s.active
                ? KDotIcon(
                    icon: KIcons.sleepTimerActive,
                    held: s.countingPaused,
                  )
                : null,
            value: s.active ? texts.pillLabel(s, queue: queue) : null,
            active: s.active,
            held: s.countingPaused,
            semanticLabel: !enabled
                ? l10n.appSidebarSleepNoTrack
                : texts.entryLabel(s, minutePrecision: true, queue: queue),
            onTap: enabled ? _open : null,
          ),
        ),
      ),
    );
  }
}
