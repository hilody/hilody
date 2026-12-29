import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../domain/results/search_place.dart';
import '../../domain/source/source_prefs.dart';
import '../source/online_source_prefs_provider.dart';
import '../source/playing_sources_provider.dart';
import 'search_cloud_accounts.dart';
import 'search_place_setting.dart';

final _log = Logger('search.scope');

/// Settings key `search.scope`: "every place" asks only the library and the
/// pinned places (`pinned`), or all of them (`all`).
final searchPinnedOnlySetting = Setting<bool>(
  'search.scope',
  false,
  decode: (raw) => switch (raw) {
    'pinned' => true,
    'all' => false,
    _ => throw const FormatException('not a scope'),
  },
  encode: (pinned) => pinned ? 'pinned' : 'all',
);

final searchPinnedOnlyProvider = settingNotifierProvider(
  searchPinnedOnlySetting,
);

/// Stores [pinned]; a failed write is logged and the choice holds for now.
void setSearchPinnedOnly(WidgetRef ref, bool pinned) {
  unawaited(
    ref
        .read(searchPinnedOnlyProvider.notifier)
        .set(pinned)
        .catchError(
          (Object e) =>
              _log.warning('search scope not saved: ${e.runtimeType}'),
        ),
  );
}

/// The pins that count: install ids and [cloudPinId]s. None without Pro.
final searchPinsProvider = Provider.autoDispose<Set<String>>(
  (ref) => ref.watch(pluginStreamingUnlockedProvider)
      ? ref.watch(onlineSourcePrefsProvider.select((p) => p.pins)).toSet()
      : const {},
);

/// Whether a place that can be searched now is pinned.
final searchHasPinnedPlaceProvider = Provider.autoDispose<bool>((ref) {
  final pins = ref.watch(searchPinsProvider);
  if (pins.isEmpty) return false;
  final sources = ref.watch(playingSourcesProvider).value ?? const [];
  final clouds = ref.watch(searchCloudAccountsProvider) ?? const [];
  return sources.any((s) => pins.contains(s.installId)) ||
      clouds.any((a) => pins.contains(cloudPinId(a.kind)));
});

/// Which places the search of every place asks: all of them, the library and
/// the pinned ones, or only the cloud account [account].
typedef EverywhereScope = ({bool pinned, String? account});

final everywhereScopeProvider = Provider.autoDispose<EverywhereScope>((ref) {
  // The chosen one, usable or not: an account removed while it is searched
  // must not turn its search into one of every place.
  final place = ref.watch(searchPlaceProvider);
  if (place is CloudPlace) return (pinned: false, account: place.accountUid);
  // With nothing pinned "Đã ghim" is every place.
  return (
    pinned:
        ref.watch(searchPinnedOnlyProvider) &&
        ref.watch(searchHasPinnedPlaceProvider),
    account: null,
  );
});
