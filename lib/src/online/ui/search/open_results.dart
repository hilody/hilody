import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/state/search_history/search_history_provider.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/link/link_text.dart';
import 'online_locations.dart';

final _log = Logger('online.search');

/// Whether the results route accepts [query] (non-blank, not too long).
bool isSearchableQuery(String query) =>
    query.trim().isNotEmpty && query.trim().runes.length <= maxQueryRunes;

/// Records [query] in the recent searches and opens its results page. Done
/// when the user comes back. A query the results route would refuse does
/// nothing.
///
/// [viaInput] first opens the input page with [query] in the box and puts
/// the results on top of it, so Back from the results lands on the input
/// page (the root page has no input page below it).
Future<void> openResults(
  BuildContext context,
  WidgetRef ref,
  String installId,
  String query, {
  bool viaInput = false,
}) async {
  final q = query.trim();
  if (!isSearchableQuery(q)) return;
  // A pasted link is never kept in the recent searches. Not awaited: a slow
  // settings write must not delay the page. A failed write is logged by type
  // only (the query is private).
  if (!isPastedLinkText(q)) {
    unawaited(
      ref.read(searchHistoryProvider.notifier).record(q).catchError((Object e) {
        _log.warning('recent search not saved: ${e.runtimeType}');
      }),
    );
  }
  if (viaInput) unawaited(context.push(OnlineLocations.input(installId, q: q)));
  await context.push(OnlineLocations.results(installId, q));
}

/// Opens the web address [url] with the install [installId] and goes straight
/// to what it stands for: the album, playlist or artist page, or the song
/// played with Now Playing open. Returns nothing to await: the pushed page is replaced, and the
/// future of a replaced push never completes.
void openOnlineLink(BuildContext context, String installId, String url) {
  unawaited(context.push(OnlineLocations.results(installId, url, open: true)));
}
