import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/playback_providers.dart';
import '../../state/sleep_estimates.dart';
import '../../state/sleep_timer_provider.dart';
import 'sleep_timer_return_focus.dart';
import 'sleep_timer_texts.dart';

export 'sleep_timer_return_focus.dart'
    show SleepTimerOpener, openSleepTimerModal;

// Where the timer is opened from and how a running one shows. The modal says
// by itself when it closes on a timer that ended ("ended" announcement), and
// the entries never announce an expiry: with a player bar, a header and the
// modal on screen at once, each of them speaking would say it two or three
// times. The pause that ends the timer is audible.

/// The desktop entry (player bar, Now Playing header): the timer icon while
/// off, a pill with what is left while running. One focus node serves both
/// looks, so focus stays on the entry when a start or Tắt swaps one for the
/// other, and returns to it when the modal closes. It is empty while no track
/// is loaded.
///
/// [opener] replaces the plain modal opening, for a screen that pins its
/// chrome while the modal is open.
class SleepTimerDesktopEntry extends ConsumerStatefulWidget {
  const SleepTimerDesktopEntry({
    super.key,
    this.placement = KPillPlacement.standard,
    this.opener,
  });

  final KPillPlacement placement;
  final SleepTimerOpener? opener;

  @override
  ConsumerState<SleepTimerDesktopEntry> createState() =>
      _SleepTimerDesktopEntryState();
}

class _SleepTimerDesktopEntryState
    extends ConsumerState<SleepTimerDesktopEntry> {
  final _focus = SleepEntryFocus(debugLabel: 'sleep timer entry');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _open() => _focus.open(context, widget.opener ?? openSleepTimerModal);

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(hasCurrentTrackProvider)) return const SizedBox.shrink();
    // Only the on / off flip rebuilds this; the pill below follows the ticks.
    final running = ref.watch(sleepTimerProvider.select((s) => s.active));
    if (!running) {
      return KIconButton(
        icon: KIcons.sleepTimer,
        tooltip: SleepTimerTexts.of(context).l10n.playbackSleepTimer,
        focusNode: _focus.node,
        onPressed: _open,
      );
    }
    return _RunningPill(
      focusNode: _focus.node,
      placement: widget.placement,
      onPressed: _open,
    );
  }
}

class _RunningPill extends ConsumerWidget {
  const _RunningPill({
    required this.focusNode,
    required this.placement,
    required this.onPressed,
  });

  final FocusNode focusNode;
  final KPillPlacement placement;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sleepTimerProvider);
    if (!s.active) return const SizedBox.shrink();
    final texts = SleepTimerTexts.of(context);
    final queue = ref.watch(queueEndShortProvider);
    return KPill(
      icon: KIcons.sleepTimerActive,
      label: texts.pillLabel(s, queue: queue),
      reservedLabels: texts.reserved(s, queueTotal: queue?.total).texts,
      held: s.countingPaused,
      placement: placement,
      focusNode: focusNode,
      tooltip: texts.entryStatusTooltip(s, queue: queue),
      semanticLabel: texts.entryLabel(s, minutePrecision: true, queue: queue),
      onPressed: onPressed,
    );
  }
}
