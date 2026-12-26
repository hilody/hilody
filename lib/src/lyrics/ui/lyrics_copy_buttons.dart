import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../media/domain/track_id.dart';
// reuse-ok: ui-no-data: type OnlineLyricsCommands, in a callback signature
import '../data/online/online_lyrics_commands.dart';
// reuse-ok: ui-no-data: enum StoreResult, to report a failed store
import '../data/online/store_result.dart';
import '../state/online/online_commands_provider.dart';
import 'lyrics_keep_notice.dart';
import 'online/online_row_info.dart';

final _log = Logger('lyrics_copy_buttons');

/// The buttons under the row whose online copy shows: an automatically found
/// one can be refused or kept, a kept one refused.
///
/// Each button closes the modal through [close], then writes. [close] returns
/// false when the modal is already closing: nothing is written then, so a
/// double tap writes once. The command is called in the same turn as the
/// close, while the modal still watches the track's lyrics: the command reads
/// what the track shows at that moment.
class LyricsCopyButtons extends ConsumerWidget {
  const LyricsCopyButtons({
    super.key,
    required this.trackId,
    required this.info,
    required this.close,
  });

  final TrackId trackId;

  /// A copy that shows ([OnlineRowInfo.selected]).
  final OnlineRowInfo info;
  final bool Function() close;

  /// Closes the modal, runs [command], then tells the user how it went:
  /// [done] on success, the failed notice when the write was refused or threw.
  void _write(
    BuildContext context,
    WidgetRef ref,
    Future<Object?> Function(OnlineLyricsCommands commands) command,
    void Function(LyricsNotices notices) done,
  ) {
    final commands = ref.read(onlineLyricsCommandsProvider);
    final notices = LyricsNotices.of(context);
    if (!close()) return;
    unawaited(
      command(commands)
          .then((result) {
            // A refused write (the track is gone, no text) is a result, not
            // an error: say so in the log and to the user.
            if (result == StoreResult.notStored) {
              _log.warning('online lyrics copy was not stored');
              notices.failed();
            } else {
              done(notices);
            }
          })
          .catchError((Object error, StackTrace stack) {
            _log.warning('online lyrics write failed', error, stack);
            notices.failed();
          }),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final auto = info.autoShown;
    // Wraps as a group when both do not fit on one line.
    return Wrap(
      spacing: KSpace.x2,
      runSpacing: KSpace.x1,
      children: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: scheme.onSecondaryContainer,
            // The row lays this out for exactly this inner padding, at every
            // text scale.
            padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
          ),
          onPressed: () => _write(
            context,
            ref,
            (c) => c.reject(trackId),
            auto ? (n) => n.refusedAuto() : (n) => n.refusedKept(),
          ),
          child: Text(l10n.lyricsChoiceReject),
        ),
        if (auto)
          FilledButton(
            onPressed: () => _write(
              context,
              ref,
              (c) => c.keepAuto(trackId),
              (n) => n.kept(info.providerName),
            ),
            child: Text(l10n.lyricsChoiceKeep),
          ),
      ],
    );
  }
}
