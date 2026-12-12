import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/ask_ai_target.dart';
import '../../../../library/ui/menus/ask_ai_entry.dart';
import '../../../../library/ui/menus/menu_page_presenter.dart'
    show menuLoadLimit;
import '../../../../media/domain/track_info.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/sleep_estimates.dart';
import '../../../../playback/state/sleep_timer_provider.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/sleep_timer/sleep_timer_entries.dart';
import '../../../../playback/ui/sleep_timer/sleep_timer_texts.dart';
import '../now_playing_playlist_actions.dart';

final _log = Logger('NowPlayingButtonRow');

/// Height of the button row.
const double nowPlayingButtonRowHeight = KActionTile.height;

/// Queue (captioned with the place, `2/11`) · Ask AI (inert until the app has
/// the chat) · Sleep timer · Playlist (adds the playing song), equal widths,
/// 56 dp tall, radius 16, 8 apart; each tile is one button from edge to edge,
/// with its caption under the icon. [KActionTileRow] shows the captions on all
/// four tiles or on none.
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
    final (index, length) = ref.watch(
      nowPlayingProvider.select((n) => (n.value?.index, n.value?.length)),
    );
    final hasSong = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId != null),
    );
    // The song's place (1-based) and the queue's length, once both are known.
    final place = index != null && length != null ? (index + 1, length) : null;
    final queueCaption = place == null
        ? l10n.playbackNavQueue
        : '${place.$1}/${place.$2}';
    final sleepReserved = ref.watch(
      sleepTimerProvider.select(
        (s) => s.active ? texts.reserved(s, queueTotal: queueTotal) : null,
      ),
    );
    return KActionTileRow(
      captions: [
        // The widest the place can be in this queue, so the captions do not
        // appear and vanish between songs.
        place == null ? l10n.playbackNavQueue : '${place.$2}/${place.$2}',
        l10n.playbackAskAi,
        l10n.playbackSleepCaption,
        ...?sleepReserved?.texts,
        l10n.playbackPlaylistCaption,
      ],
      tiles: [
        KActionTile(
          icon: KIcons.queueMusic,
          caption: queueCaption,
          tooltip: place == null
              ? l10n.playbackNavQueue
              : l10n.playbackQueuePosition(place.$1, place.$2),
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
          icon: KIcons.playlistAdd,
          caption: l10n.playbackPlaylistCaption,
          tooltip: l10n.playbackAddToPlaylist,
          onPressed: hasSong ? () => _addPlayingToPlaylist(context) : null,
        ),
      ],
    );
  }
}

/// Reads the playing song's info and opens the "add to playlist" picker for
/// it, as the song menu does. A song gone from the library, or a read that
/// fails, says so in a toast; a page left meanwhile does nothing.
Future<void> _addPlayingToPlaylist(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final root = Navigator.of(context, rootNavigator: true).context;
  final l10n = AppLocalizations.of(context);
  final id = container.read(nowPlayingProvider).value?.trackId;
  if (id == null) return;
  final TrackInfo? info;
  try {
    // A failing read is retried by the provider for about 38 s: stop waiting
    // at the limit the song menus use.
    info = await container
        .read(trackInfoProvider(id).future)
        .timeout(menuLoadLimit);
  } on Object catch (e, s) {
    _log.warning('reading the playing song failed', e, s);
    if (context.mounted && root.mounted) {
      showAppSnackBar(root, l10n.libraryInfoLoadFailed);
    }
    return;
  }
  if (!context.mounted) return;
  if (info == null) {
    if (root.mounted) showAppSnackBar(root, l10n.libraryNotFoundMessage);
    return;
  }
  await addCurrentToPlaylist(context, info);
}
