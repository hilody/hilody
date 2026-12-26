import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: appDatabaseProvider, to hand the database to songIds
import '../../../database/state/database_providers.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/domain/playback_commands.dart';
import '../../../playback/state/playback_providers.dart';
// reuse-ok: ui-no-data: queries songIds: the ids of a scope in its sort
import '../../data/browse/song_ids_query.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/sort_order.dart';
import '../../domain/browse/song_scope.dart';
import '../../state/play/play_requests.dart';

export '../../state/play/play_requests.dart'
    show PlayRequests, playRequestsProvider, playIds;

final _log = Logger('library.play');

/// Plays [ids] from [index] (a tap on a row). The queue is the list as shown.
Future<void> playFrom(
  WidgetRef ref,
  BuildContext context,
  List<TrackId> ids,
  int index,
  PlayContext playContext,
) => _run(
  ref.read,
  context,
  (commands) => playIds(commands, ids, playContext, startIndex: index),
  isEmpty: ids.isEmpty,
);

/// [playFrom] for later (a SnackBar action): holds on to nothing of the row,
/// which may be gone by then.
VoidCallback playFromLater(
  BuildContext context,
  List<TrackId> ids,
  int index,
  PlayContext playContext,
) {
  final container = ProviderScope.containerOf(context, listen: false);
  final root = Navigator.of(context, rootNavigator: true).context;
  return () {
    if (!root.mounted) return;
    unawaited(
      _run(
        container.read,
        root,
        (commands) => playIds(commands, ids, playContext, startIndex: index),
        isEmpty: ids.isEmpty,
      ),
    );
  };
}

/// Plays [ids] in order from the first.
Future<void> playAll(
  WidgetRef ref,
  BuildContext context,
  List<TrackId> ids,
  PlayContext playContext,
) => _run(
  ref.read,
  context,
  (commands) => playIds(commands, ids, playContext),
  isEmpty: ids.isEmpty,
);

/// Plays [ids] shuffled, starting at a random one.
Future<void> shuffleAll(
  WidgetRef ref,
  BuildContext context,
  List<TrackId> ids,
  PlayContext playContext,
) => _run(
  ref.read,
  context,
  (commands) => playIds(commands, ids, playContext, shuffle: true),
  isEmpty: ids.isEmpty,
);

/// Reads the ids of a scope in the order of a list's default sort; tests
/// replace it to hold a read back.
typedef ScopeIdsReader = Future<List<TrackId>> Function(
  SongScope scope,
  SortOrder sort,
);

final scopeIdsReaderProvider = Provider<ScopeIdsReader>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (scope, sort) => songIds(db, scope, sort, '');
});

/// Reads the tracks of [scope] in [sort] (default: the default order of
/// [list]) at the moment
/// of the call (a ▶ button on a tile that does not hold the ids), then plays
/// them. The tile may leave the tree during the read (a scan refresh, a
/// scroll): everything needed is taken before the read, so the play still
/// happens. [orElse] is played when [scope] holds nothing.
Future<void> playScope(
  WidgetRef ref,
  BuildContext context,
  SongScope scope,
  BrowseList list,
  PlayContext playContext, {
  SortOrder? sort,
  SongScope? orElse,
}) => _playScoped(
  ref,
  context,
  scope,
  list,
  playContext,
  shuffle: false,
  sort: sort,
  orElse: orElse,
);

Future<void> _playScoped(
  WidgetRef ref,
  BuildContext context,
  SongScope scope,
  BrowseList list,
  PlayContext playContext, {
  required bool shuffle,
  SortOrder? sort,
  SongScope? orElse,
}) async {
  final requests = ref.read(playRequestsProvider.notifier);
  // reuse-ok: play-request: contract site: number in the synchronous part, isNewest right before playTracks
  final request = requests.begin();
  final read = ref.read(scopeIdsReaderProvider);
  final commands = ref.read(playbackCommandsProvider);
  final l10n = AppLocalizations.of(context);
  final message = l10n.libraryPlayFailed;
  final nothing = l10n.libraryNothingToPlay;
  // The root navigator outlives the tile, so the failure can still be shown.
  final root = Navigator.of(context, rootNavigator: true).context;
  try {
    final order = sort ?? defaultSortOf(list);
    var ids = await read(scope, order);
    if (ids.isEmpty && orElse != null) ids = await read(orElse, order);
    if (!requests.isNewest(request)) {
      _log.fine('play request $request dropped: a newer one started');
      return;
    }
    if (ids.isEmpty) {
      if (root.mounted) showAppSnackBar(root, nothing);
      return;
    }
    await playIds(commands, ids, playContext, shuffle: shuffle);
  } on Object catch (e, s) {
    _log.warning('playing a scope failed', e, s);
    if (root.mounted) showAppSnackBar(root, message);
  }
}

Future<void> _run(
  T Function<T>(ProviderListenable<T>) read,
  BuildContext context,
  Future<void> Function(PlaybackCommands commands) action, {
  required bool isEmpty,
}) async {
  final l10n = AppLocalizations.of(context);
  // The root navigator outlives the tile, so the failure can still be shown.
  final root = Navigator.of(context, rootNavigator: true).context;
  if (isEmpty) {
    showAppSnackBar(root, l10n.libraryNothingToPlay);
    return;
  }
  // reuse-ok: play-request: begin only: a newer play supersedes older pending requests; this path plays without its own isNewest check
  read(playRequestsProvider.notifier).begin();
  final commands = read(playbackCommandsProvider);
  final message = l10n.libraryPlayFailed;
  try {
    await action(commands);
  } on Object catch (e, s) {
    _log.warning('playback request failed', e, s);
    if (root.mounted) showAppSnackBar(root, message);
  }
}
