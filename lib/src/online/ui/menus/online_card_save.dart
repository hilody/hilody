import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: only the type RunCancel, passed in by the caller
import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart' show DetailRead;
import '../../domain/contract/source_scripts.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/paging/card_page_merge.dart';
import '../../state/actions/online_fetch_play.dart'
    show detailRowCards, detailTailCards;
import '../../state/actions/online_library_state.dart'
    show savedArtistLine, savedItemKindOf;
import '../../state/detail/detail_call.dart';
import '../../state/detail/detail_key.dart';
import '../../state/online_browse_providers.dart';
import '../rows/online_card_lines.dart' show onlineCardArtist;
import 'online_save_flow.dart';

final _log = Logger('online.card_save');

Future<({DetailKey key, DetailRead read})?> _fetchDetailCard(
  ProviderContainer container,
  BuildContext root, {
  required String installId,
  required OnlineCard card,
  required RunCancel cancel,
  required String failedMessage,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(root);
  if (messenger == null) return null;
  final row = container.read(installedPluginProvider(installId)).value;
  final scripts = container.read(onlineSourceScriptsProvider(installId));
  if (row == null || scripts is! SourceReady) {
    showAppSnackBarOn(messenger, failedMessage);
    return null;
  }
  final DetailKey key = (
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
      showAppSnackBarOn(messenger, failedMessage);
    }
    return null;
  }
  if (!messenger.mounted || !root.mounted) return null;
  return switch (result) {
    OnlineAbandoned() => null,
    OnlineFailed() => () {
      showAppSnackBarOn(messenger, failedMessage);
      return null;
    }(),
    OnlineOk(:final value) => (key: key, read: value),
  };
}

/// Saves an album, playlist or artist [card] as a playlist: one page run
/// (cancelled with [cancel]), then the same path as the page: at once, or
/// through the dialog seeded with that first answer. The rows are the page's
/// own `tracks` (paging follows them); an artist's list sections come after
/// as the tail, as on the page.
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
  final fetched = await _fetchDetailCard(
    container,
    root,
    installId: installId,
    card: card,
    cancel: cancel,
    failedMessage: l10n.playlistSaveFailed,
  );
  if (fetched == null || !root.mounted) return;
  final detail = fetched.read.detail;
  final tracks = detailRowCards(detail);
  final tail = detailTailCards(card.kind, detail);
  if (tracks.isEmpty && tail.isEmpty) {
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
    }
    return;
  }
  final first = firstCardPage(tracks, detail.next);
  await saveAsNewPlaylist(
    container,
    root,
    SaveSnapshot(
      key: fetched.key,
      title: detail.header?.title ?? card.title,
      sourceName: sourceName,
      cards: first.cards,
      next: first.next,
      seenNext: first.seenNext,
      pages: first.pages,
      total: detail.header?.trackCount,
      tail: tail,
    ),
  );
}

/// Saves an online album or playlist [card] to the library: guards in-flight
/// per `(installId, kind, remoteId)` across the initial fetch, any paged
/// loader run, and the DB write.
Future<void> saveDetailCardToLibrary(
  ProviderContainer container,
  BuildContext root, {
  required String installId,
  required OnlineCard card,
  required String sourceName,
  required RunCancel cancel,
}) {
  if (savedItemKindOf(card.kind) == null) return Future.value();
  return guardOnlineLibrarySave(
    container,
    (installId: installId, kind: card.kind, remoteId: card.id),
    () async {
      final l10n = AppLocalizations.of(root);
      final messenger = ScaffoldMessenger.maybeOf(root);
      final fetched = await _fetchDetailCard(
        container,
        root,
        installId: installId,
        card: card,
        cancel: cancel,
        failedMessage: l10n.libraryAddToLibraryFailed,
      );
      if (fetched == null || !root.mounted) return;
      final detail = fetched.read.detail;
      final tracks = detailRowCards(detail);
      if (tracks.isEmpty) {
        if (messenger != null && messenger.mounted) {
          showAppSnackBarOn(messenger, l10n.libraryAddToLibraryFailed);
        }
        return;
      }
      final first = firstCardPage(tracks, detail.next);
      final header = detail.header;
      await saveToLibraryGuarded(
        container,
        root,
        SaveSnapshot(
          key: fetched.key,
          title: header?.title ?? card.title,
          sourceName: sourceName,
          cards: first.cards,
          next: first.next,
          seenNext: first.seenNext,
          pages: first.pages,
          total: header?.trackCount,
        ),
        artistLine: savedArtistLine(
          card.kind,
          artists: header?.artists ?? const [],
          subtitle: header?.subtitle,
          fallback: onlineCardArtist(card),
        ),
        year: header?.year,
        alreadyCapped: first.capped,
      );
    },
  );
}
