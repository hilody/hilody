import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/ai/state/tool_env_provider.dart';
import 'package:kanaru/src/ai/ui/track_actions.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/domain/removed_queue_entry.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/player_controller.dart';

import '../../lyrics/support/lyrics_harness.dart';
import '../../support/fake_playback_commands.dart';

/// Only the tool play call is used; everything else would be a test bug.
class _ToolPlayer implements PlayerController {
  final plays = <List<TrackId>>[];

  @override
  Future<ToolPlayResult> playTracksForTool(
    List<TrackId> visible, {
    required String contextLabel,
    int startIndex = 0,
  }) async {
    plays.add(visible);
    return (previous: null, previousIndex: null, shuffled: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  _toolBeatsScope();

  testWidgets('a chat row tap beats a held scope read', (tester) async {
    final commands = FakePlaybackCommands();
    final read = Completer<List<TrackId>>();
    final c = await _pumpScope(tester, [
      playbackCommandsProvider.overrideWithValue(commands),
      scopeIdsReaderProvider.overrideWithValue((scope, sort) => read.future),
    ]);
    await tester.tap(find.text('scope'));
    await tester.pump();
    await c.read(chatTrackActionsProvider).play(const TrackId(5));
    read.complete([const TrackId(9)]);
    await tester.pump();
    await tester.pump();
    expect(
      [for (final call in commands.calls) call.tracks],
      [
        [const TrackId(5)],
      ],
    );
  });

  test('the assistant play tool takes the newest play number', () async {
    final player = _ToolPlayer();
    final h = LyricsHarness(
      extra: [playerControllerProvider.overrideWithValue(player)],
    );
    addTearDown(h.dispose);
    final env = h.container.read(_envProvider);
    final older = h.container.read(playRequestsProvider.notifier).begin();
    await env.playbackWrite.play([1], startIndex: 0, contextLabel: 'AI');
    expect(
      h.container.read(playRequestsProvider.notifier).isNewest(older),
      isFalse,
    );
    expect(player.plays.single, [const TrackId(1)]);
  });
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

void _toolBeatsScope() {
  testWidgets('a tool play during a held scope read wins; the scope drops', (
    tester,
  ) async {
    final player = _ToolPlayer();
    final commands = FakePlaybackCommands();
    final read = Completer<List<TrackId>>();
    final h = LyricsHarness(
      extra: [
        playerControllerProvider.overrideWithValue(player),
        playbackCommandsProvider.overrideWithValue(commands),
        scopeIdsReaderProvider.overrideWithValue((scope, sort) => read.future),
      ],
    );
    addTearDown(h.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: h.container,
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
    await tester.tap(find.text('scope'));
    await tester.pump();
    final env = h.container.read(_envProvider);
    await env.playbackWrite.play([1], startIndex: 0, contextLabel: 'AI');
    read.complete([const TrackId(9)]);
    await tester.pump();
    await tester.pump();
    expect(player.plays.single, [const TrackId(1)]);
    expect(commands.calls, isEmpty);
  });
}

final _envProvider = Provider((ref) => buildToolEnv(ref));
