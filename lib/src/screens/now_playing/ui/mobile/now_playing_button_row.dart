import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/ask_ai_target.dart';
import '../../../../library/ui/menus/ask_ai_entry.dart';
import '../../../../playback/state/sleep_estimates.dart';
import '../../../../playback/state/sleep_timer_provider.dart';
import '../../../../playback/ui/sleep_timer/sleep_timer_entries.dart';
import '../../../../playback/ui/sleep_timer/sleep_timer_texts.dart';

/// Height of the button row.
const double nowPlayingButtonRowHeight = KActionTile.height;

/// Queue · Ask AI (inert until the app has the chat) · Sleep timer · Sound
/// (inert until the audio sheet exists), equal widths, 56 dp tall, radius 16,
/// 8 apart; each tile is one button from edge to edge, with its caption under
/// the icon. [KActionTileRow] shows the captions on all four tiles or on none.
class NowPlayingButtonRow extends ConsumerWidget {
  const NowPlayingButtonRow({super.key, required this.onQueue});

  /// Opens the queue sheet; null leaves the button inert.
  final VoidCallback? onQueue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final askAi = ref.watch(askAiEntryProvider);
    final l10n = AppLocalizations.of(context);
    final texts = SleepTimerTexts.of(context);
    // Only a change of the reserved texts of a run rebuilds the row, not a
    // tick. The queue's length sizes the end-of-queue count.
    final queueTotal = ref.watch(queueEndShortProvider.select((q) => q?.total));
    final sleepReserved = ref.watch(
      sleepTimerProvider.select(
        (s) => s.active ? texts.reserved(s, queueTotal: queueTotal) : null,
      ),
    );
    return KActionTileRow(
      captions: [
        l10n.playbackNavQueue,
        l10n.playbackAskAi,
        l10n.playbackSleepCaption,
        ...?sleepReserved?.texts,
        l10n.playbackSound,
      ],
      tiles: [
        KActionTile(
          icon: KIcons.queueMusic,
          caption: l10n.playbackNavQueue,
          tooltip: l10n.playbackNavQueue,
          onPressed: onQueue,
        ),
        KActionTile(
          icon: KIcons.ai,
          caption: l10n.playbackAskAi,
          tooltip: askAi == null
              ? '${l10n.playbackAskAi} · ${l10n.appComingSoon}'
              : l10n.playbackAskAi,
          onPressed: askAi == null
              ? null
              : () => askAi.ask(context, const AskAiTarget.nowPlaying()),
        ),
        const SleepTimerTile(),
        KActionTile(
          icon: KIcons.volume,
          caption: l10n.playbackSound,
          tooltip: '${l10n.playbackSound} · ${l10n.appComingSoon}',
          onPressed: null,
        ),
      ],
    );
  }
}
