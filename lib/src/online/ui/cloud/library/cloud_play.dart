import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger, Widget;
import 'package:flutter/widgets.dart';

import '../../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: appDatabaseProvider, to build OnlineFavoriteLocators
import '../../../../database/state/database_providers.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../library/state/play/play_requests.dart';
import '../../../../library/ui/favorite_heart_button.dart';
import '../../../../library/ui/membership/favorite_flows.dart';
import '../../../../media/domain/play_context.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/state/playback_providers.dart';
// reuse-ok: ui-no-data: builds OnlineFavoriteLocators, a database lookup
import '../../../data/lookup/online_favorite_locators.dart';
import '../../../state/actions/online_favorite_locators_provider.dart'
    show favoriteMemberOf;
import '../../../state/actions/online_library_state.dart'
    show onlineLibraryLocatorsProvider;

final _log = Logger('cloud.play');

const _agreeLimit = Duration(seconds: 2);

/// Live set of song locators for [accountUid] that are currently in Favorites.
final cloudFavoriteLocatorsProvider = StreamProvider.autoDispose
    .family<Set<String>, String>(
      (ref, accountUid) =>
          OnlineFavoriteLocators(ref.watch(appDatabaseProvider))
              .watch(accountUid),
    );

/// One-shot lookup of which song locators for a cloud source are in the library.
final cloudLibraryLocatorsProvider = onlineLibraryLocatorsProvider;

/// Maps song locator to persisted [TrackId] for the last playback started on a
/// cloud list, so the currently playing row can highlight itself.
class CloudPlayedIds extends Notifier<Map<String, TrackId>> {
  CloudPlayedIds(this.listKey);

  final String listKey;

  @override
  Map<String, TrackId> build() => const {};

  void record(Map<String, TrackId> idsByLocator) {
    if (!ref.mounted) return;
    state = idsByLocator;
  }
}

final cloudPlayedIdsProvider = NotifierProvider.autoDispose
    .family<CloudPlayedIds, Map<String, TrackId>, String>(CloudPlayedIds.new);

/// Display title of a browsed cloud song.
String cloudSongTitle(CloudSongItem song) {
  final tagged = song.serverTags?.title.trim();
  if (tagged != null && tagged.isNotEmpty) return tagged;
  final raw = song.relPath.isNotEmpty ? song.relPath : song.locator;
  final name = raw.split('/').where((s) => s.isNotEmpty).lastOrNull ?? raw;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

/// Display artist line of a browsed cloud song, or null when missing.
String? cloudSongArtist(CloudSongItem song) {
  final artists = song.serverTags?.artists;
  if (artists == null || artists.isEmpty) return null;
  final joined = artists
      .map((a) => a.trim())
      .where((a) => a.isNotEmpty)
      .join(', ');
  return joined.isEmpty ? null : joined;
}

/// Duration of a browsed cloud song, or null when unknown.
Duration? cloudSongDuration(CloudSongItem song) {
  final ms = song.serverTags?.durationMs;
  return ms != null && ms > 0 ? Duration(milliseconds: ms) : null;
}

/// Ensures `tracks` rows for [items] via [browseTrackWriterProvider] and starts
/// playback on the shared [playRequestsProvider] request guard.
Future<void> playCloudSongs(
  ProviderContainer container,
  BuildContext context, {
  required String accountUid,
  required List<CloudSongItem> items,
  required PlayContext playContext,
  String? listKey,
  int? startIndex,
  bool shuffle = false,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (items.isEmpty) {
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryNothingToPlay);
    }
    return;
  }
  final requests = container.read(playRequestsProvider.notifier);
  // reuse-ok: play-request: contract site: number in the synchronous part, isNewest right before playIds
  final request = requests.begin();
  final writer = container.read(browseTrackWriterProvider);
  final commands = container.read(playbackCommandsProvider);
  try {
    final ids = await writer.ensureTrack(
      accountUid,
      items,
      priorityIndex: startIndex ?? 0,
    );
    if (!requests.isNewest(request)) return;
    if (listKey != null && ids.length == items.length) {
      container.read(cloudPlayedIdsProvider(listKey).notifier).record({
        for (var i = 0; i < ids.length; i++) items[i].locator: ids[i],
      });
    }
    await playIds(
      commands,
      ids,
      playContext,
      startIndex: startIndex,
      shuffle: shuffle,
    );
  } on Object catch (e) {
    _log.warning('cloud play failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryPlayFailed);
    }
  }
}

/// Favorite heart button on a cloud song row. Ensures the track row on demand
/// via [browseTrackWriterProvider] before updating Favorites.
class CloudFavoriteButton extends ConsumerStatefulWidget {
  const CloudFavoriteButton({
    super.key,
    required this.accountUid,
    required this.song,
  });

  final String accountUid;
  final CloudSongItem song;

  @override
  ConsumerState<CloudFavoriteButton> createState() =>
      _CloudFavoriteButtonState();
}

class _CloudFavoriteButtonState extends ConsumerState<CloudFavoriteButton> {
  bool? _intended;
  bool _written = false;
  int _writeNo = 0;
  Timer? _agree;

  bool? get _member => favoriteMemberOf(
    ref.read(cloudFavoriteLocatorsProvider(widget.accountUid)),
    widget.song.locator,
  );

  @override
  void didUpdateWidget(CloudFavoriteButton old) {
    super.didUpdateWidget(old);
    if (old.song.locator != widget.song.locator ||
        old.accountUid != widget.accountUid) {
      _clear();
    }
  }

  @override
  void dispose() {
    _agree?.cancel();
    super.dispose();
  }

  void _clear() {
    _agree?.cancel();
    _agree = null;
    _writeNo++;
    _written = false;
    _intended = null;
  }

  @override
  Widget build(BuildContext context) {
    final member = ref.watch(
      cloudFavoriteLocatorsProvider(widget.accountUid)
          .select((s) => favoriteMemberOf(s, widget.song.locator)),
    );
    ref.listen(
      cloudFavoriteLocatorsProvider(widget.accountUid)
          .select((s) => favoriteMemberOf(s, widget.song.locator)),
      (_, now) {
        final intended = _intended;
        if (intended == null) return;
        // Unknown again, agreed, or the write is done and the database moved on.
        if (now == null || now == intended || _written) setState(_clear);
      },
    );
    return FavoriteHeartButton(
      favorite: member == null ? false : (_intended ?? member),
      onPressed: member == null ? null : _press,
    );
  }

  Future<void> _press() async {
    if (_intended != null) return;
    final current = _member;
    if (current == null) return;
    final intended = !current;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = AppLocalizations.of(context).libraryFavoriteFailed;
    final writer = ref.read(browseTrackWriterProvider);
    final accountUid = widget.accountUid;
    final song = widget.song;
    final mine = ++_writeNo;
    setState(() {
      _intended = intended;
      _written = false;
    });
    final List<TrackId> ids;
    try {
      ids = await writer.ensureTrack(accountUid, [song]);
    } on Object catch (e) {
      _log.warning('cloud favorite write failed: ${e.runtimeType}');
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, failed);
      }
      if (mounted && _writeNo == mine) setState(_clear);
      return;
    }
    if (!mounted || _writeNo != mine) return;
    final done = intended
        ? await favoriteAndSay(context, ids)
        : await unfavoriteAndSay(
            context,
            ids,
            singleTitle: cloudSongTitle(song),
          );
    if (!mounted || _writeNo != mine) return;
    if (!done) {
      setState(_clear);
      return;
    }
    if (_member == intended) {
      setState(_clear);
      return;
    }
    _written = true;
    _agree = Timer(_agreeLimit, () {
      if (mounted && _writeNo == mine) setState(_clear);
    });
  }
}
