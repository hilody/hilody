import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/state/search_history/search_history_provider.dart';
import '../../domain/contract/contract_limits.dart';
import 'online_locations.dart';

final _log = Logger('online.search');

/// Whether the results route accepts [query] (non-blank, not too long).
bool isSearchableQuery(String query) =>
    query.trim().isNotEmpty && query.trim().runes.length <= maxQueryRunes;

/// Records [query] in the recent searches and opens its results page. Done
/// when the user comes back. A query the results route would refuse does
/// nothing.
Future<void> openResults(
  BuildContext context,
  WidgetRef ref,
  String installId,
  String query,
) async {
  final q = query.trim();
  if (!isSearchableQuery(q)) return;
  // Not awaited: a slow settings write must not delay the page. A failed
  // write is logged by type only (the query is private).
  unawaited(
    ref.read(searchHistoryProvider.notifier).record(q).catchError((Object e) {
      _log.warning('recent search not saved: ${e.runtimeType}');
    }),
  );
  await context.push(OnlineLocations.results(installId, q));
}
