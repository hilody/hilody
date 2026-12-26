import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/ask_ai_target.dart';
import '../../../../library/state/track_search_provider.dart';
import '../../../../library/ui/menus/ask_ai_entry.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/state/sleep_timer_provider.dart';
import '../../../../playback/ui/sleep_timer/sleep_timer_modal.dart';
import '../../../../playback/ui/sleep_timer/sleep_timer_texts.dart';
import '../favorite_button.dart';

/// The icons beside the text of the round cover: ♥, Ask AI, the sleep timer
/// and ⋮, each with a 48 target. A button that is not there (no song, no
/// chat) leaves its place.
class NowPlayingArcColumn extends ConsumerWidget {
  const NowPlayingArcColumn({
    super.key,
    required this.trackId,
    required this.onMore,
  });

  final TrackId? trackId;
  final VoidCallback onMore;

  static const double _side = kMinInteractiveDimension;
  static const EdgeInsets _padding = EdgeInsets.all((_side - KIconSize.md) / 2);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final askAi = ref.watch(askAiEntryProvider);
    final texts = SleepTimerTexts.of(context);
    // Whole minutes: the column is not rebuilt each second.
    final (running, label) = ref.watch(
      sleepTimerProvider.select(
        (s) => (s.active, texts.menuLabel(s, minutePrecision: true)),
      ),
    );
    final id = trackId;
    final aiBlocked =
        askAi != null &&
        id != null &&
        (ref.watch(aiBlockedTrackProvider(id)).value ?? false);
    Widget slot(Widget? child) =>
        SizedBox.square(dimension: _side, child: child);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        slot(
          id == null
              ? null
              : FavoriteButton(trackId: id, padding: _padding, color: color),
        ),
        slot(
          askAi == null
              ? null
              : KIconButton(
                  icon: KIcons.ai,
                  padding: _padding,
                  color: color,
                  tooltip: aiBlocked
                      ? l10n.libraryAiNotForSong
                      : l10n.playbackAskAi,
                  // A screen reader hears what the button is, then why not.
                  semanticLabel: aiBlocked
                      ? '${l10n.playbackAskAi}, ${l10n.libraryAiNotForSong}'
                      : null,
                  onPressed: aiBlocked
                      ? null
                      : () => unawaited(
                          askAi.ask(context, const AskAiTarget.nowPlaying()),
                        ),
                ),
        ),
        slot(
          KIconButton(
            icon: KIcons.sleepTimer,
            padding: _padding,
            color: running ? Theme.of(context).colorScheme.primary : color,
            badgeDot: running,
            tooltip: label,
            onPressed: () => unawaited(showSleepTimer(context)),
          ),
        ),
        slot(
          KIconButton(
            // reuse-ok: more-button: player colour and padding, which KMoreButton does not take
            icon: KIcons.moreVert,
            padding: _padding,
            color: color,
            tooltip: l10n.playbackMore,
            onPressed: onMore,
          ),
        ),
      ],
    );
  }
}
