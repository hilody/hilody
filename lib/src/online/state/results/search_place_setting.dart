import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../domain/results/search_place.dart';
import '../source/playing_sources_provider.dart';

final _log = Logger('search.place');

/// Settings key `search.place`: the place chosen on the Search screen.
final searchPlaceSetting = Setting<SearchPlace>(
  'search.place',
  const LibraryPlace(),
  decode: (raw) => raw is String
      ? SearchPlace.decode(raw)
      : throw const FormatException('not a string'),
  encode: (place) => place.encode(),
);

final searchPlaceProvider = settingNotifierProvider(searchPlaceSetting);

/// The place the Search screen uses now (see [usablePlace]).
final activeSearchPlaceProvider = Provider<SearchPlace>((ref) {
  final playing = ref.watch(playingSourcesProvider).value ?? const [];
  return usablePlace(ref.watch(searchPlaceProvider), [
    for (final row in playing) row.installId,
  ]);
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
