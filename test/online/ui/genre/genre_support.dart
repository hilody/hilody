import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/widgets.dart' show BuildContext, Widget;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/tables.dart' show PluginRow;
import 'package:kanaru/src/online/domain/contract/genre_list.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/state/browse/browse_key.dart';
import 'package:kanaru/src/online/state/online_browse_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:material_ui/material_ui.dart' show Brightness;

import '../../state/browse/browse_test_support.dart'
    show FakeBrowse, testScripts;
import '../online_ui_support.dart';
import '../source/source_page_support.dart' show BrowsePlay;

import '../../state/genre/genre_rig.dart' show genreOf;

export '../../state/genre/genre_rig.dart' show genreOf, genresOk;

/// The key the genre pages build from the fake install row.
final BrowseKey genreBrowseKey = (
  installId: sourceId,
  installedAt: audius().installedAt,
  packageSha256: audius().packageSha256,
);

const genreCaps = OnlineCapabilities(genre: true, home: true);

class GenreEnv {
  GenreEnv(this.h, this.client, this.play);

  final OnlineHarness h;
  final FakeBrowse client;
  final BrowsePlay play;
}

/// Pumps the online routes over a stub root and opens [location] (a genre
/// route) with [extra], with a [FakeBrowse] the test answers by hand.
Future<GenreEnv> pumpGenre(
  WidgetTester tester, {
  String? location,
  Object? extra,
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  OnlineCapabilities capabilities = genreCaps,
  AsyncValue<PluginRow?>? plugin,
  List<Override> overrides = const [],
  Widget? Function(BuildContext)? rootBody,
  List<Widget> shellTrailing = const [],
}) async {
  final client = FakeBrowse();
  final play = BrowsePlay();
  final h = await pumpOnline(
    tester,
    location: '/online',
    width: width,
    textScale: textScale,
    brightness: brightness,
    plugin: plugin,
    rootBody: rootBody,
    shellTrailing: shellTrailing,
    overrides: [
      onlineBrowseClientProvider.overrideWithValue(client),
      onlineSourceScriptsProvider(sourceId)
          .overrideWith((ref) => ref.watch(testScripts)),
      onlinePlayActionProvider.overrideWithValue(play),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      ...overrides,
    ],
  );
  h.container.read(testCapabilities.notifier).set(capabilities);
  if (location != null) {
    unawaited(h.router.push(location, extra: extra));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
  return GenreEnv(h, client, play);
}

String get genresLocation => OnlineLocations.genres(sourceId);

String genreLocation(String input) => OnlineLocations.genre(sourceId, input);

GenreList sampleGenres() => GenreList([
  GenreGroup(
    genres: [
      genreOf('Pop', input: 'pop'),
      genreOf('Rock', input: 'rock'),
    ],
  ),
  GenreGroup(
    title: 'Mood',
    genres: [
      genreOf('Chill', input: 'chill'),
      genreOf('Focus', input: 'focus'),
      genreOf('Workout', input: 'workout'),
      genreOf('Sleep', input: 'sleep'),
    ],
  ),
  GenreGroup(genres: [genreOf('Jazz', input: 'jazz')]),
]);
