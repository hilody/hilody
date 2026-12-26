import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/data/online/online_lyrics_commands.dart';
import 'package:hilody/src/lyrics/data/online/store_result.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/state/lyrics_choice_commands.dart';
import 'package:hilody/src/lyrics/state/online/online_commands_provider.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/lyrics_for_track_modal.dart';
import 'package:hilody/src/lyrics/ui/lyrics_settings_link.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/memory_settings_store.dart';

/// Records the choice writes; nothing touches a database.
class RecordingChoiceCommands implements LyricsChoiceCommands {
  final calls = <String>[];

  @override
  Future<void> setOff(TrackId id) async => calls.add('off:${id.value}');

  @override
  Future<void> setFile(TrackId id) async => calls.add('file:${id.value}');

  @override
  Future<void> clear(TrackId id) async => calls.add('clear:${id.value}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records keep / reject; the real commands need a database.
class RecordingOnlineCommands implements OnlineLyricsCommands {
  final calls = <String>[];

  /// When set, every write throws it after it was recorded.
  Object? error;

  /// What keepAuto answers.
  StoreResult keepResult = StoreResult.stored;

  @override
  Future<StoreResult> keepAuto(TrackId track) async {
    calls.add('keepAuto:${track.value}');
    if (error != null) throw error!;
    return keepResult;
  }

  /// The writes of "Dùng lời này": track, plugin, remote id, plugin name.
  @override
  Future<StoreResult> keep(
    TrackId track,
    LyricsCandidate result, {
    required String providerName,
  }) async {
    calls.add(
      'keep:${track.value}:${result.providerId}:${result.remoteId}:'
      '$providerName',
    );
    if (error != null) throw error!;
    return keepResult;
  }

  /// What keepPlaying answers.
  StoreResult keepPlayingResult = StoreResult.stored;

  @override
  Future<StoreResult> keepPlaying(TrackId track) async {
    calls.add('keepPlaying:${track.value}');
    if (error != null) throw error!;
    return keepPlayingResult;
  }

  @override
  Future<StoreResult> reject(TrackId track) async {
    calls.add('reject:${track.value}');
    if (error != null) throw error!;
    return StoreResult.stored;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// What [openModal] gives back.
class OpenedModal {
  OpenedModal(this.container, this.choices, this.online, this.router);

  final ProviderContainer container;
  final RecordingChoiceCommands choices;
  final RecordingOnlineCommands online;
  final GoRouter router;

  String get location =>
      router.routerDelegate.currentConfiguration.last.matchedLocation;
}

/// Opens "Lời cho bài này" for track 1 showing [lyrics], with the writes
/// recorded and [overrides] (the plugin state) applied.
Future<OpenedModal> openModal(
  WidgetTester tester,
  TrackLyrics lyrics, {
  List<Override> overrides = const [],
  Size size = const Size(400, 800),
  double textScale = 1,
  bool disableAnimations = false,
}) async {
  final choices = RecordingChoiceCommands();
  final online = RecordingOnlineCommands();
  final container = ProviderContainer(
    overrides: [
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      trackLyricsProvider.overrideWith((ref, id) => lyrics),
      playingLyricsProvider.overrideWith(
        (ref) => PlayingLyrics(
          entryId: 1,
          trackId: const TrackId(1),
          lyrics: lyrics,
        ),
      ),
      lyricsChoiceCommandsProvider.overrideWithValue(choices),
      onlineLyricsCommandsProvider.overrideWithValue(online),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showLyricsForTrack(context, const TrackId(1)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: lyricsSettingsLocation,
        builder: (_, _) => const Scaffold(body: Text('settings page')),
      ),
      GoRoute(
        path: '/settings/plugins',
        builder: (_, state) =>
            Scaffold(body: Text('store ${state.uri.queryParameters['kind']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: app!,
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.tap(find.text('open'));
  // Not pumpAndSettle: a running search draws a spinner that never settles.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return OpenedModal(container, choices, online, router);
}
