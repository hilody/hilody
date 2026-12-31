import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/ui/browse/play_actions.dart';
import 'package:hilody/src/library/ui/selection/selection_bar.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../support/detail_fixture.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'selection_support.dart';

class _PendingPlayback extends FakePlaybackCommands {
  final result = Completer<bool>();
  @override
  Future<bool> playTracks(
    List<TrackId> tracks, {
    int? startIndex,
    bool shuffle = false,
    required PlayContext context,
  }) async {
    await super.playTracks(
      tracks,
      startIndex: startIndex,
      shuffle: shuffle,
      context: context,
    );
    return result.future;
  }
}

/// The selection panel takes its play number after its own duration read
/// (the documented exception); these tests pin both sides of that.
void main() {
  late FakePlaybackCommands playback;
  late List<Completer<List<TrackId>>> scopeReads;
  late Completer<void> durationRead;

  Future<LibraryHarness> pump(WidgetTester tester) async {
    playback = FakePlaybackCommands();
    scopeReads = [];
    durationRead = Completer();
    final h = await pumpLibrary(
      tester,
      initial: '/library/albums',
      playback: playback,
      selectionBar: const LibrarySelectionBar(),
      overrides: [
        scopeIdsReaderProvider.overrideWithValue((scope, sort) {
          final read = Completer<List<TrackId>>();
          scopeReads.add(read);
          return read.future;
        }),
        selectionDurationReaderProvider.overrideWithValue((db, ids) async {
          await durationRead.future;
          return (durationMs: 0, absent: <TrackId>[]);
        }),
      ],
    );
    await addAlbum(h, 'Album 1', 'Artist 1', year: 2001);
    await addAlbum(h, 'Album 2', 'Artist 2', year: 2002);
    await h.settle(tester);
    await tester.tap(byIconButton('List'));
    await h.settle(tester, rounds: 1);
    return h;
  }

  testWidgets(
    'a playback failure still shows after the selection panel closes',
    (tester) async {
      final pending = _PendingPlayback();
      final h = await pumpSelection(tester, playback: pending);
      h.selection.addRange((await allIds(h)).take(2));
      await pumpSummary(tester, h);
      final play = byIconButton('Play all selected');
      await tester.tap(play);
      await pumpSummary(tester, h);
      expect(pending.calls, hasLength(1));
      h.selection.clear();
      await h.settle(tester);
      expect(play, findsNothing);
      final failure = find.text('Could not start playback');
      expect(failure, findsNothing);
      pending.result.completeError(StateError('Playback failed'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(failure, findsOneWidget);
      await unmountApp(tester);
    },
  );

  testWidgets('a panel closed during the duration read takes no number', (
    tester,
  ) async {
    final h = await pump(tester);
    final ids = await allIds(h);
    await tester.tap(byIconButton('Play album').first);
    await tester.pump();
    expect(scopeReads, hasLength(1));

    h.selection.addRange(ids.take(2));
    await pumpSummary(tester, h);
    await tester.tap(byIconButton('Play all selected'));
    await tester.pump();
    // The panel closes while its duration read is still pending.
    h.selection.clear();
    await h.settle(tester, rounds: 2);
    durationRead.complete();
    await tester.pump();

    scopeReads.single.complete([ids.first]);
    await tester.pump();
    final call = playback.calls.single as PlayTracksCall;
    expect(call.tracks, [ids.first]);
    expect(call.context.kind, PlayContextKind.album);
    await unmountApp(tester);
  });

  testWidgets('a play started during the duration read is replaced by the '
      'selection', (tester) async {
    final h = await pump(tester);
    final ids = await allIds(h);
    h.selection.addRange(ids.take(2));
    await pumpSummary(tester, h);
    await tester.tap(byIconButton('Play all selected'));
    await tester.pump();

    await tester.tap(byIconButton('Play album').last);
    await tester.pump();
    scopeReads.single.complete([ids.last]);
    await tester.pump();
    expect(playback.calls, hasLength(1));
    expect(playback.calls.single.tracks, [ids.last]);

    durationRead.complete();
    await tester.pump();
    await tester.pump();
    expect(playback.calls, hasLength(2));
    final last = playback.calls.last as PlayTracksCall;
    expect(last.tracks, ids.take(2).toList());
    expect(last.context.kind, PlayContextKind.selection);
    await unmountApp(tester);
  });
}
