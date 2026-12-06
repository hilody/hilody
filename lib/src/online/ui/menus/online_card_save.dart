import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart' show DetailRead;
import '../../domain/contract/source_scripts.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/paging/card_page_merge.dart';
import '../../state/actions/online_fetch_play.dart' show detailPlayCards;
import '../../state/detail/detail_call.dart';
import '../../state/online_browse_providers.dart';
import 'online_save_flow.dart';

final _log = Logger('online.card_save');

/// Saves an album or playlist [card] as a playlist: one `album` / `playlist`
/// run (cancelled with [cancel]), then the same path as the page: at once, or
/// through the dialog seeded with that first answer.
Future<void> saveDetailCard(
  ProviderContainer container,
  BuildContext root, {
  required String installId,
  required OnlineCard card,
  required String sourceName,
  required RunCancel cancel,
}) async {
  final l10n = AppLocalizations.of(root);
  final messenger = ScaffoldMessenger.maybeOf(root);
  if (messenger == null) return;
  final row = container.read(installedPluginProvider(installId)).value;
  final scripts = container.read(onlineSourceScriptsProvider(installId));
  if (row == null || scripts is! SourceReady) {
    showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
    return;
  }
  final key = (
    browse: (
      installId: installId,
      installedAt: row.installedAt,
      packageSha256: row.packageSha256,
    ),
    kind: card.kind,
    id: card.id,
  );
  final OnlineResult<DetailRead> result;
  try {
    result = await detailRun(
      container.read(onlineBrowseClientProvider),
      scripts.scripts,
      card.kind,
      card.id,
      cancel: cancel,
    );
  } on Object catch (e) {
    // A bad id is refused before any run starts.
    _log.warning('card save fetch failed: ${e.runtimeType}');
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
    }
    return;
  }
  if (!messenger.mounted || !root.mounted) return;
  switch (result) {
    case OnlineAbandoned():
      return;
    case OnlineFailed():
      showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
    case OnlineOk(:final value):
      final tracks = detailPlayCards(card.kind, value.detail);
      if (tracks.isEmpty) {
        showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
        return;
      }
      final first = firstCardPage(tracks, value.detail.next);
      await saveAsNewPlaylist(
        container,
        root,
        SaveSnapshot(
          key: key,
          title: value.detail.header?.title ?? card.title,
          sourceName: sourceName,
          cards: first.cards,
          next: first.next,
          seenNext: first.seenNext,
          pages: first.pages,
          total: value.detail.header?.trackCount,
        ),
      );
  }
}
