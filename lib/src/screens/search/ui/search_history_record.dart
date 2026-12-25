import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../library/state/search_history/search_history_provider.dart';

final _log = Logger('search.history');

/// Puts [query] on top of the recent searches. A failed write is logged by
/// type only (queries are private) and never stops what the user asked for.
void recordSearch(WidgetRef ref, String query) {
  if (query.trim().isEmpty) return;
  unawaited(
    ref
        .read(searchHistoryProvider.notifier)
        .record(query)
        .catchError(
          (Object e) =>
              _log.warning('recent search not saved: ${e.runtimeType}'),
        ),
  );
}
