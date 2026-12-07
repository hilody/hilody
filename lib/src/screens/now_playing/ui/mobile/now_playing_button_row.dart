import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/ask_ai_target.dart';
import '../../../../library/ui/menus/ask_ai_entry.dart';
import '../../../../playback/ui/sleep_timer/sleep_timer_entries.dart';

/// Height of the button row.
const double nowPlayingButtonRowHeight = KActionTile.height;

/// Queue · Ask AI (inert until the app has the chat) · Sleep timer · Sound
/// (inert until the audio sheet exists), equal widths, 52 dp tall, radius 16,
/// 8 apart; each tile is one button from edge to edge.
class NowPlayingButtonRow extends ConsumerWidget {
  const NowPlayingButtonRow({super.key, required this.onQueue});

  /// Opens the queue sheet; null leaves the button inert.
  final VoidCallback? onQueue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final askAi = ref.watch(askAiEntryProvider);
    final l10n = AppLocalizations.of(context);
    return Row(
      spacing: KSpace.x2,
      children: [
        Expanded(
          child: KActionTile(
            icon: KIcons.queueMusic,
            tooltip: l10n.playbackNavQueue,
            onPressed: onQueue,
          ),
        ),
        Expanded(
          child: KActionTile(
            icon: KIcons.ai,
            tooltip: askAi == null
                ? '${l10n.playbackAskAi} · ${l10n.appComingSoon}'
                : l10n.playbackAskAi,
            onPressed: askAi == null
                ? null
                : () => askAi.ask(context, const AskAiTarget.nowPlaying()),
          ),
        ),
        const Expanded(child: SleepTimerTile()),
        Expanded(
          child: KActionTile(
            icon: KIcons.volume,
            tooltip: '${l10n.playbackSound} · ${l10n.appComingSoon}',
            onPressed: null,
          ),
        ),
      ],
    );
  }
}
