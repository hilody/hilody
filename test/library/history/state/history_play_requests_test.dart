import 'dart:async';

import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/history/history_models.dart';
import 'package:kanaru/src/library/state/browse/song_list_providers.dart';
import 'package:kanaru/src/library/state/history/history_actions.dart';
import 'package:kanaru/src/library/state/history/history_providers.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

import '../../../support/fake_playback_commands.dart';
import 'fake_history_store.dart';

/// A history store whose "all played" read waits for the test.
class _HeldStore extends FakeHistoryStore {
  final release = Completer<List<TrackId>>();

  @override
  Future<List<TrackId>> playedTracksNewestFirst() => release.future;
}

/// Plays that throw, as a player that failed.
class _ThrowingCommands extends FakePlaybackCommands {
  @override
  Future<void> playTracks(
    List<TrackId> tracks, {
    int startIndex = 0,
    bool shuffle = false,
    required PlayContext context,
  }) async => throw StateError('boom');
}

/// A ▶ button that runs the real `playScope`.
class _ScopeButton extends ConsumerWidget {
  const _ScopeButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton(
    onPressed: () => playScope(
      ref,
      context,
      const SongScope.genre('a'),
      BrowseList.songs,
      const PlayContext(PlayContextKind.songs),
    ),
    child: const Text('scope'),
  );
}

/// Pumps the ▶ button over [overrides] and returns its container.
Future<ProviderContainer> _pumpScope(
  WidgetTester tester,
  List<Override> overrides,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: const MaterialApp(
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: _ScopeButton()),
      ),
    ),
  );
  return ProviderScope.containerOf(tester.element(find.byType(_ScopeButton)));
}

void main() {
  late FakePlaybackCommands commands;
  late List<TrackInfo> infos;
  late ProviderContainer c;

  ProviderContainer make(FakeHistoryStore store) => ProviderContainer(
    overrides: [
      historyStoreProvider.overrideWithValue(store),
      playbackCommandsProvider.overrideWithValue(commands),
      trackRowLoaderProvider.overrideWithValue(
        (ids) async => [
          for (final id in ids) infos.firstWhere((i) => i.id == id),
        ],
      ),
    ],
  );

  setUp(() {
    commands = FakePlaybackCommands();
    infos = [info(1), info(3)];
  });
  tearDown(() => c.dispose());

  const rowContext = PlayContext(PlayContextKind.songs);

  test('play all history dropped by a row tap made during its reads', () async {
    final store = _HeldStore();
    c = make(store);
    final pending = c.read(historyActionsProvider).playAllHistory();
    // The Songs row tap: takes its number, plays at once.
    c.read(playRequestsProvider.notifier).begin();
    await playIds(commands, [const TrackId(3)], rowContext);
    store.release.complete([const TrackId(1)]);
    expect(await pending, isTrue, reason: 'superseded: nothing to report');
    expect(
      [for (final call in commands.calls) call.tracks],
      [
        [const TrackId(3)],
      ],
    );
  });

  testWidgets('a day play beats a held scope read', (tester) async {
    final read = Completer<List<TrackId>>();
    c = await _pumpScope(tester, [
      historyStoreProvider.overrideWithValue(FakeHistoryStore()),
      playbackCommandsProvider.overrideWithValue(commands),
      scopeIdsReaderProvider.overrideWithValue((scope, sort) => read.future),
    ]);
    await tester.tap(find.text('scope'));
    await tester.pump();
    final day = HistoryDay(DateTime(2026, 6, 1), [
      play(1, 2026, track: infos[0]),
    ]);
    expect(await c.read(historyActionsProvider).playDay(day), isTrue);
    read.complete([const TrackId(9)]);
    await tester.pump();
    await tester.pump();
    expect(
      [for (final call in commands.calls) call.tracks],
      [
        [const TrackId(1)],
      ],
    );
  });

  test('play all history plays when nothing newer started', () async {
    final store = _HeldStore();
    c = make(store);
    final pending = c.read(historyActionsProvider).playAllHistory();
    store.release.complete([const TrackId(1)]);
    expect(await pending, isTrue);
    expect(commands.calls.single.tracks, [const TrackId(1)]);
  });

  test('a read error answers false so the caller can say so', () async {
    final store = _HeldStore();
    c = make(store);
    final pending = c.read(historyActionsProvider).playAllHistory();
    store.release.completeError(StateError('read failed'));
    expect(await pending, isFalse);
    expect(commands.calls, isEmpty);
  });

  test('a throwing player answers false', () async {
    commands = _ThrowingCommands();
    c = make(FakeHistoryStore());
    final day = HistoryDay(DateTime(2026, 6, 1), [
      play(1, 2026, track: infos[0]),
    ]);
    expect(await c.read(historyActionsProvider).playDay(day), isFalse);
  });
}
