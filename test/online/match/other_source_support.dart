import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/data/match/play_match_store.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/online/ui/match/open_other_source.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/state/play_failure_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/memory_settings_store.dart';
import 'match_fakes.dart';

/// The song is `a1` of Audius; its row is [songRow].
const songRow = TrackId(1);
const songKey = (installId: 'audius', itemId: 'a1');

const songInfo = TrackInfo(
  id: songRow,
  title: 'Hello',
  artist: 'Adele',
  durationMs: 200000,
  status: TrackAvailability.remote,
  relPath: 'a1',
  remote: RemoteTrackInfo(sourceId: 1, installId: 'audius', locator: 'a1'),
);

class FakeStore implements PlayMatchStore {
  StoredMatch? chosen;
  TrackInfo? chosenInfo;
  final forgotten = <({String installId, String itemId})>[];

  /// Holds a read until completed.
  Completer<void>? gate;

  @override
  Future<StoredMatch?> chosenOf(({String installId, String itemId}) key) async {
    await gate?.future;
    return chosen;
  }

  @override
  Future<void> forget(({String installId, String itemId}) key) async {
    forgotten.add(key);
    chosen = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeWriter implements OnlineTrackWriter {
  final written = <String>[];

  @override
  Future<List<TrackId>> upsertCards(
    String installId,
    List<OnlineCard> cards,
  ) async {
    written.addAll([for (final c in cards) '$installId/${c.id}']);
    return [for (final _ in cards) const TrackId(50)];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// `openOtherSource` over fakes, in Vietnamese.
class OtherSourceRig {
  final matcher = FakeMatcher();
  final store = FakeStore();
  final writer = FakeWriter();

  /// `playOriginal`: (track, entry).
  final originals = <(TrackId, int?)>[];

  /// `playNow`: (track, replaced entry).
  final swaps = <(TrackId, int?)>[];

  /// What marks the song as blocked.
  PlayFailureKind? failure;
  bool removed = false;
  bool locked = false;

  /// The sources that play are not read yet.
  bool sourcesLoading = false;

  /// No other source than the song's own plays.
  bool onlyOwnSource = false;

  /// The entry that plays now.
  NowPlaying? playing;

  List<Override> get menuOverrides => [
    onlineCapabilitiesProvider('audius')
        .overrideWithValue(const OnlineCapabilities()),
    playMatchStoreProvider.overrideWithValue(store),
    playMatcherProvider.overrideWithValue(matcher),
    onlineTrackWriterProvider.overrideWithValue(writer),
    trackRowLoaderProvider.overrideWithValue(
      (ids) async => [
        if (ids.contains(songRow)) songInfo,
        if (store.chosenInfo case final info? when ids.contains(info.id)) info,
      ],
    ),
    playFailuresProvider.overrideWithValue({
      if (failure case final kind?) songRow: PlayFailure(kind),
    }),
    remoteSourcesProvider.overrideWithValue(
      RemoteSources({
        for (final (id, name) in [('audius', 'Audius'), ('yt', 'YouTube')])
          id: RemoteSourceEntry(
            name: name,
            live: id != 'audius' || !removed,
            account: null,
            locked: id == 'audius' && locked,
          ),
      }),
    ),
    playingSourcesProvider.overrideWithValue(
      sourcesLoading
          ? const AsyncLoading()
          : AsyncData([
              playingRow('audius'),
              if (!onlyOwnSource) playingRow('yt'),
            ]),
    ),
    playOverrulesProvider.overrideWithValue(ValueNotifier(0)),
    nowPlayingProvider.overrideWith(
      (ref) => Stream.value(playing ?? const NowPlaying()),
    ),
    playOriginalProvider.overrideWithValue((track, {entryId}) async {
      originals.add((track, entryId));
    }),
    playNowProvider.overrideWithValue((id, {replacing}) async {
      swaps.add((id, replacing));
    }),
    settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
  ];

  /// Pumps a button that opens the sheet for the song (from queue entry
  /// [entryId]), and presses it.
  Future<void> open(
    WidgetTester tester, {
    int? entryId,
    double width = 412,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: menuOverrides,
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: const Locale('vi'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                ref.watch(nowPlayingProvider);
                return TextButton(
                  onPressed: () => unawaited(
                    openOtherSource(
                      ProviderScope.containerOf(context, listen: false),
                      context,
                      otherSongOf(songInfo, entryId: entryId)!,
                    ),
                  ),
                  child: const Text('open'),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await press(tester);
  }

  /// Opens the sheet again.
  Future<void> press(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    // A spinner may stay: pump by time.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

Future<void> tapText(WidgetTester tester, Pattern text) async {
  await tester.tap(find.textContaining(text));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
