import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:material_ui/material_ui.dart';

import 'support/flow_harness.dart';
import 'support/picker_host.dart';

final _en = AppLocalizationsEn();

AddToPlaylistRequest _selection(FlowEnv env) => AddToPlaylistRequest(
  tracks: env.tracks,
  sourceLabel: '',
  fromSelection: true,
);

/// Opens the picker over [request] with every track of [env] selected.
Future<LibrarySelection> _start(
  WidgetTester tester,
  FlowEnv env,
  AddToPlaylistRequest request,
) async {
  await env.start(tester, request: request);
  final container = ProviderScope.containerOf(
    tester.element(find.byType(Scaffold)),
  );
  final notifier = container.read(librarySelectionProvider.notifier)
    ..addRange(env.tracks);
  expect(container.read(librarySelectionProvider).ids, env.tracks);
  return notifier;
}

List<TrackId> _selected(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold)))
        .read(librarySelectionProvider)
        .ids;

void main() {
  final en = l10nOf('en');

  testWidgets('songs of the selection added to a playlist: selection cleared', (
    tester,
  ) async {
    final env = await FlowEnv.open(tester);
    final a = await env.playlist(tester, 'A');
    await _start(tester, env, _selection(env));

    await tick(tester, 'A');
    await pressAdd(tester);
    await pumpFlowUntil(tester, () => toast('Added 3 songs to “A”'));
    await pumpFlowUntil(tester, () => env.ended);

    expect((await env.held(tester, a)).length, 3);
    expect(_selected(tester), isEmpty);
  });

  testWidgets('into a new playlist: selection cleared', (tester) async {
    final env = await FlowEnv.open(tester);
    await _start(tester, env, _selection(env));

    await tick(tester, 'New playlist…');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Road trip');
    await tester.tap(find.text(en.playlistPickerNewConfirm));
    await tester.pumpAndSettle();
    await pressAdd(tester);
    await pumpFlowUntil(tester, () => env.ended);

    expect(await env.exists(tester, 'Road trip'), isTrue);
    expect(_selected(tester), isEmpty);
  });

  testWidgets('a cancelled picker keeps the selection', (tester) async {
    final env = await FlowEnv.open(tester);
    await env.playlist(tester, 'A');
    await _start(tester, env, _selection(env));

    await tick(tester, 'A');
    await tester.tap(find.text(en.playlistCancel));
    await pumpFlowUntil(tester, () => env.ended);

    expect(_selected(tester), env.tracks);
  });

  testWidgets('a failed add keeps the picker and the selection, and a retry '
      'that works clears it', (tester) async {
    final env = await FlowEnv.open(tester);
    final a = await env.playlist(tester, 'A');
    await _start(tester, env, _selection(env));
    env.store.addArgumentErrors = 2;

    await tick(tester, 'A');
    await pressAdd(tester);
    await pumpFlowUntil(tester, () => footerError(en.playlistAddFailed));
    expect(_selected(tester), env.tracks);

    await pressAdd(tester);
    await pumpFlowUntil(tester, () => env.ended);
    expect((await env.held(tester, a)).length, 3);
    expect(_selected(tester), isEmpty);
  });

  testWidgets('every song already there: the toast says nothing was added '
      'and the selection stays for another playlist', (tester) async {
    final env = await FlowEnv.open(tester);
    await env.playlist(tester, 'A', env.tracks);
    await _start(tester, env, _selection(env));

    await tick(tester, 'A');
    await pressAddAndWaitForQuestion(tester);
    await answerAlready(tester, en, en.playlistAlreadySkip);
    await pumpFlowUntil(tester, () => env.ended);

    expect(find.byType(SnackBar), findsOneWidget);
    expect(_selected(tester), env.tracks);
  });

  testWidgets('adding something that is not the selection leaves it alone', (
    tester,
  ) async {
    final env = await FlowEnv.open(tester);
    await env.playlist(tester, 'A');
    await _start(tester, env, env.request([env.tracks[0]]));

    await tick(tester, 'A');
    await pressAdd(tester);
    await pumpFlowUntil(tester, () => toast('Added 1 song to “A”'));
    await pumpFlowUntil(tester, () => env.ended);

    expect(_selected(tester), env.tracks);
  });

  testWidgets('a song added to the selection while the picker was open keeps '
      'it', (tester) async {
    final env = await FlowEnv.open(tester);
    await env.playlist(tester, 'A');
    final request = AddToPlaylistRequest(
      tracks: env.tracks.sublist(0, 2),
      sourceLabel: '',
      fromSelection: true,
    );
    await env.start(tester, request: request);
    final selection = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    ).read(librarySelectionProvider.notifier)..addRange(request.tracks);
    expect(_selected(tester), request.tracks);
    // A third song is selected while the picker is open.
    selection.toggle(env.tracks[2]);
    expect(_selected(tester), env.tracks);

    await tick(tester, 'A');
    await pressAdd(tester);
    await pumpFlowUntil(tester, () => env.ended);

    expect(
      _selected(tester),
      env.tracks,
      reason: 'a song outside the add keeps the selection',
    );
  });

  testWidgets('a song that left the selection meanwhile (a scan dropped it) '
      'does not keep the rest', (tester) async {
    final env = await FlowEnv.open(tester);
    await env.playlist(tester, 'A');
    final selection = await _start(tester, env, _selection(env));
    selection.toggle(env.tracks[1]);

    await tick(tester, 'A');
    await pressAdd(tester);
    await pumpFlowUntil(tester, () => env.ended);

    expect(_selected(tester), isEmpty);
  });

  testWidgets('dragged closed: asks only while the choice differs', (
    tester,
  ) async {
    final env = await FlowEnv.open(tester);
    final a = await env.playlist(tester, 'A');
    await env.start(tester);
    // The first flick may only bring the sheet down to its lower stop.
    Future<void> flickDown() async {
      for (var i = 0; i < 2; i++) {
        if (find.text(_en.playlistDiscardTitle).evaluate().isNotEmpty) return;
        if (find.text(_en.playlistPickerTitle).evaluate().isEmpty) return;
        await tester.fling(
          find.text(_en.playlistPickerTitle),
          const Offset(0, 200),
          1500,
        );
        await tester.pumpAndSettle();
      }
    }

    await tick(tester, 'A');
    await flickDown();
    expect(find.text(_en.playlistDiscardTitle), findsOneWidget);
    await tester.tap(find.text(_en.playlistDiscardKeep));
    await tester.pumpAndSettle();
    expect(ticked(tester, 'A'), isTrue);

    // Back to what it opened with: nothing to lose.
    await tick(tester, 'A');
    await flickDown();
    expect(find.text(_en.playlistDiscardTitle), findsNothing);
    expect(find.text(_en.playlistPickerTitle), findsNothing);

    await env.reopen(tester);
    await tick(tester, 'A');
    await flickDown();
    await tester.tap(find.text(_en.playlistDiscardConfirm));
    await tester.pumpAndSettle();
    expect(find.text(_en.playlistPickerTitle), findsNothing);
    expect(await env.held(tester, a), isEmpty);
  });
}
