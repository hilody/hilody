import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_choice_commands.dart';
import 'package:hilody/src/lyrics/state/online/search_once_provider.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/lyrics_settings_link.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/queue_neighbours.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/up_next_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/memory_settings_store.dart';
import 'online/modal_harness.dart' show RecordingChoiceCommands;
import 'online/online_ui_overrides.dart';
import 'picker/picker_harness.dart' show pickerOverrides;

/// Choice writes that end when the test says so.
class SlowChoiceCommands extends RecordingChoiceCommands {
  Completer<void>? gate;

  @override
  Future<void> clear(TrackId id) async {
    await super.clear(id);
    await gate?.future;
  }
}

class _Playing extends Notifier<PlayingLyrics> {
  _Playing(this._first);

  final PlayingLyrics _first;

  @override
  PlayingLyrics build() => _first;

  void set(PlayingLyrics playing) => state = playing;
}

/// A lyrics block of Now Playing in a routed app whose actions are recorded.
class LyricBlockHost {
  LyricBlockHost(TrackLyrics lyrics)
    : _playing = NotifierProvider(() => _Playing(_of(1, lyrics)));

  final NotifierProvider<_Playing, PlayingLyrics> _playing;
  final choices = SlowChoiceCommands();

  /// The songs looked up again.
  final retried = <TrackId>[];

  /// What a song shows once it is searched on request; null: it stays.
  TrackLyrics? afterSearch;
  int lyricsScreens = 0;
  DateTime clock = DateTime.utc(2026, 11, 23, 12);
  late final ProviderContainer container;
  late final GoRouter router;

  static PlayingLyrics _of(int id, TrackLyrics lyrics) =>
      PlayingLyrics(entryId: id, trackId: TrackId(id), lyrics: lyrics);

  void play(int id, TrackLyrics lyrics) =>
      container.read(_playing.notifier).set(_of(id, lyrics));

  void stop() => container.read(_playing.notifier).set(PlayingLyrics.none);

  Set<TrackId> get searched => container.read(lyricsSearchOnceProvider);

  String get location =>
      router.routerDelegate.currentConfiguration.last.matchedLocation;

  /// Lets a double tap's time pass.
  void later() => clock = clock.add(const Duration(seconds: 1));

  /// Pumps what [block] builds with the callback that opens the lyrics
  /// screen.
  Future<void> pump(
    WidgetTester tester,
    Widget Function(VoidCallback openLyrics) block,
  ) async {
    container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        lyricsClockProvider.overrideWithValue(
          () => clock.millisecondsSinceEpoch,
        ),
        playingLyricsProvider.overrideWith((ref) {
          final playing = ref.watch(_playing);
          final after = afterSearch;
          final id = playing.trackId;
          return after != null &&
                  id != null &&
                  ref.watch(lyricsSearchOnceProvider).contains(id)
              ? _of(id.value, after)
              : playing;
        }),
        playingLyricsLineProvider.overrideWithValue(0),
        trackLyricsProvider.overrideWith((ref, id) => const LyricsNone()),
        // What the deck reads beside the lyrics.
        nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
        upNextProvider.overrideWithValue(const NoNeighbour()),
        lyricsRetryProvider.overrideWithValue(retried.add),
        lyricsChoiceCommandsProvider.overrideWithValue(choices),
        ...onlineUiOverrides(sources: [lyricsSource('netease')]),
        ...pickerOverrides(),
      ],
    );
    addTearDown(container.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [block(() => lyricsScreens++)]),
            ),
          ),
        ),
        GoRoute(
          path: lyricsSettingsLocation,
          builder: (_, state) => Scaffold(
            body: Text('settings ${state.uri.queryParameters['section']}'),
          ),
        ),
        GoRoute(
          path: '/settings/plugins',
          builder: (_, state) => Scaffold(
            body: Text('store ${state.uri.queryParameters['kind']}'),
          ),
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
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
  }
}
