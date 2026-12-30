import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../domain/results/search_place.dart';
import '../source/playing_sources_provider.dart';
import 'search_cloud_accounts.dart';

final _log = Logger('search.place');

/// Settings key `search.place`: the place chosen on the Search screen. Until
/// one is chosen it is every place (see [usablePlace] for no source).
final searchPlaceSetting = Setting<SearchPlace>(
  'search.place',
  const AllPlaces(),
  decode: (raw) => raw is String
      ? SearchPlace.decode(raw)
      : throw const FormatException('not a string'),
  encode: (place) => place.encode(),
);

final searchPlaceProvider = settingNotifierProvider(searchPlaceSetting);

/// The place the Search screen uses now (see [usablePlace]).
final activeSearchPlaceProvider = Provider<SearchPlace>((ref) {
  final playing = ref.watch(playingSourcesProvider).value ?? const [];
  final clouds = ref.watch(searchCloudAccountsProvider) ?? const [];
  return usablePlace(
    ref.watch(searchPlaceProvider),
    [for (final row in playing) row.installId],
    cloudUids: [for (final account in clouds) account.uid],
  );
});

/// Stores [place]; a failed write is logged and the choice holds for now.
void chooseSearchPlace(WidgetRef ref, SearchPlace place) {
  unawaited(
    ref
        .read(searchPlaceProvider.notifier)
        .set(place)
        .catchError(
          (Object e) =>
              _log.warning('search place not saved: ${e.runtimeType}'),
        ),
  );
}

/// Settings key `search.onlyResults`: the places that failed or found nothing
/// are left out of the search of every place.
final searchOnlyResultsSetting = Setting<bool>(
  'search.onlyResults',
  false,
  decode: (raw) =>
      raw is bool ? raw : throw const FormatException('not a bool'),
  encode: (value) => value,
);

final searchOnlyResultsProvider = settingNotifierProvider(
  searchOnlyResultsSetting,
);

/// Stores [value]; a failed write is logged and the choice holds for now.
void setSearchOnlyResults(WidgetRef ref, bool value) {
  unawaited(
    ref
        .read(searchOnlyResultsProvider.notifier)
        .set(value)
        .catchError(
          (Object e) =>
              _log.warning('search filter not saved: ${e.runtimeType}'),
        ),
  );
}
