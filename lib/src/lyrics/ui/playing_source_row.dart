import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/format/duration_clock.dart';
import '../../library/ui/covers/source_mark.dart';
import '../../media/domain/track_id.dart';
// reuse-ok: ui-no-data: type OnlineLyricsCommands, read to run a command
import '../data/online/online_lyrics_commands.dart';
// reuse-ok: ui-no-data: enum PlayingFetchResult, to pick the notice
import '../data/online/playing_source_fetch.dart';
// reuse-ok: ui-no-data: enum StoreResult, to report a failed store
import '../data/online/store_result.dart';
import '../domain/online/playing_run.dart';
import '../domain/online/playing_source_info.dart';
import '../state/online/online_commands_provider.dart';
import '../state/online/playing_source_fetch_provider.dart';
import 'online/online_source_providers.dart';
import 'lyrics_keep_notice.dart';
import 'lyrics_spinner.dart';
import 'online/online_labels.dart';

final _log = Logger('playing_source_row');

/// The words of a failed run: "lỗi mạng", "cần cấu hình"…
String playingFailureText(AppLocalizations l10n, PlayingRunFailure failure) =>
    switch (failure) {
      PlayingRunFailure.network => l10n.lyricsFailShortNetwork,
      PlayingRunFailure.needsConfig => l10n.lyricsFailShortNeedsConfig,
      PlayingRunFailure.rateLimited => l10n.lyricsFailShortRateLimited,
      PlayingRunFailure.noAnswer => l10n.lyricsFailShortNoAnswer,
    };

/// The first row of "Lời cho bài này" for a track of an online source that has
/// lyrics: the plugin's icon and name, and what the source can give now.
///
/// A found copy is chosen with one tap (the modal closes in the same turn as
/// the write); a source that was not asked, is off, or failed fetches once on
/// tap, and the row turns into the chosen one when lyrics arrive. A run goes
/// on when the modal closes: only what was captured before the await is used
/// afterwards.
class PlayingSourceRow extends ConsumerWidget {
  const PlayingSourceRow({
    super.key,
    required this.trackId,
    required this.info,
    required this.close,
    this.pickerContext,
    this.below,
  });

  final TrackId trackId;
  final PlayingSourceInfo info;
  final bool Function() close;
  final BuildContext? Function()? pickerContext;

  /// [SelectionRow.below].
  final Widget? below;

  /// Starts the one-off fetch. The run belongs to the app, not to this row.
  void _fetch(BuildContext context, WidgetRef ref) {
    final picker = pickerContext;
    final fetch = ref.read(playingSourceFetchProvider);
    final notices = LyricsNotices.of(context);
    final l10n = AppLocalizations.of(context);
    final name = info.name;
    unawaited(
      fetch
          .fetch(trackId)
          .then((result) {
            if (result == PlayingFetchResult.used ||
                result == PlayingFetchResult.cached) {
              // Over the modal while it is open, else on the page.
              final target = picker?.call();
              final host =
                  target != null &&
                      target.mounted &&
                      ModalRoute.of(target)?.isCurrent == true
                  ? target
                  : context;
              if (host.mounted && ModalRoute.of(host)?.isCurrent == true) {
                KSheetToastHost.show(host, l10n.lyricsToastFetched(name));
              } else {
                notices.fetched(name);
              }
            }
          })
          .catchError((Object error, StackTrace stack) {
            _log.warning('playing source fetch failed', error, stack);
          }),
    );
  }

  /// Closes the modal and keeps the source's lyrics for the track in the same
  /// turn (the command reads what the track shows at that moment).
  void _use(BuildContext context, WidgetRef ref) {
    final OnlineLyricsCommands commands = ref.read(
      onlineLyricsCommandsProvider,
    );
    final notices = LyricsNotices.of(context);
    if (!close() || info.selected) return;
    unawaited(
      commands
          .keepPlaying(trackId)
          .then((result) {
            if (result == StoreResult.notStored) {
              _log.warning('playing source lyrics were not stored');
              notices.failed();
            }
          })
          .catchError((Object error, StackTrace stack) {
            _log.warning(
              'keeping the playing source lyrics failed',
              error,
              stack,
            );
            notices.failed();
          }),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = info.state;
    final Widget subtitle = switch (state) {
      PlayingRowState.running => Row(
        children: [
          LyricsSpinner(
            size: KIconSize.xs,
            color: scheme.onSurfaceVariant,
            strokeWidth: 1.5,
          ),
          const KGap(KSpace.x2),
          Flexible(child: Text(l10n.lyricsSourceRowRunning(info.name))),
        ],
      ),
      PlayingRowState.found => Text(_foundText(l10n)),
      PlayingRowState.missed => Text(l10n.lyricsSourceRowMissed),
      PlayingRowState.failed => Text(
        l10n.lyricsSourceRowFailed(
          playingFailureText(l10n, info.failure ?? PlayingRunFailure.noAnswer),
        ),
      ),
      PlayingRowState.notAsked => Text(l10n.lyricsSourceRowNotAsked),
    };
    final fetches =
        state == PlayingRowState.failed || state == PlayingRowState.notAsked;
    return SelectionRow(
      leading: SourceMark.plugin(
        info.providerId,
        info.name,
        size: KIconSize.md,
        removed: ref.watch(onlineSourceRemovedProvider(info.providerId)),
      ),
      title: Text(info.name),
      subtitle: subtitle,
      selected: state == PlayingRowState.found && info.selected,
      enabled:
          state != PlayingRowState.running && state != PlayingRowState.missed,
      onTap: switch (state) {
        PlayingRowState.found => () => _use(context, ref),
        _ when fetches => () => _fetch(context, ref),
        _ => null,
      },
      trailingAction: state == PlayingRowState.failed
          ? SelectionRowAction.text(
              label: l10n.lyricsSourceRowRetry,
              onPressed: () => _fetch(context, ref),
            )
          : null,
      below: below,
    );
  }

  /// "Karaoke · 3:20", "Đồng bộ · 3:20", "Thường · 3:20", "Nhạc không lời · 3:20";
  /// the length is left out when the track has none.
  String _foundText(AppLocalizations l10n) => [
    info.instrumental
        ? l10n.lyricsOnlineInstrumental
        : onlineKindLabel(l10n, info.kind),
    if (info.duration != null) formatClock(info.duration!),
  ].join(' · ');
}
