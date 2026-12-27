import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/bubble_player.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/memory_settings_store.dart';

/// The whole app on a phone with a current song and the small player as a
/// pill resting at [place] on the right; it never tucks without [hideAfter].
Future<ProviderContainer> pumpBubbleApp(
  WidgetTester tester, {
  double width = 400,
  double height = 800,
  double place = 1,
  int hideAfter = 0,
  MemorySettingsStore? settings,
  List<Override> overrides = const [],
  Override? firstRunRequired,
  bool Function()? hasTrack,
  NowPlaying nowPlaying = NowPlaying.none,
}) async {
  final store = settings ?? MemorySettingsStore();
  await store.write('appearance.small_player', 'bubble');
  await store.write('appearance.bubble_hide_after', hideAfter);
  await store.write('appearance.bubble_place', {
    'side': 'right',
    'height': place,
  });
  return pumpHilodyApp(
    tester,
    width: width,
    height: height,
    settings: store,
    firstRunRequired: firstRunRequired,
    nowPlaying: nowPlaying,
    overrides: [
      hasCurrentTrackProvider.overrideWith((ref) => hasTrack?.call() ?? true),
      ...overrides,
    ],
  );
}

final bubblePlayer = find.byType(BubblePlayer);

/// The pill as drawn: 4 around its 48 dp cover.
Rect pillBox(WidgetTester tester) => tester
    .getRect(
      find.descendant(of: bubblePlayer, matching: find.byType(TrackCover)),
    )
    .inflate(4);

bool pillHidden(WidgetTester tester) =>
    tester.widget<KFloatingPill>(find.byType(KFloatingPill)).hidden;
