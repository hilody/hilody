import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/selection/selection_bar.dart';
import 'package:hilody/src/library/ui/selection/selection_row.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../support/detail_fixture.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'selection_support.dart';

const _cleared = 'Deselected 3 songs';

final _panel = find.byType(KSelectionPanel);

/// The count on the button row (the page shows its own).
final _count = find.descendant(of: _panel, matching: find.text('3 songs'));

/// The mobile bar with three songs picked, in an order no list has.
Future<(LibraryHarness, List<TrackId>)> _pick(
  WidgetTester tester, {
  bool docked = true,
  FakePlaybackCommands? playback,
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/songs',
    playback: playback,
    selectionBar: LibrarySelectionBar(docked: docked),
  );
  await addAlbum(h, 'Album 1', 'Artist 1', year: 2001);
  await h.settle(tester);
  final all = await allIds(h);
  final ids = [all[2], all[0], all[1]];
  h.selection.addRange(ids);
  await h.settle(tester);
  return (h, ids);
}

/// A drag from the count, on the button row.
Future<void> _drag(WidgetTester tester, Offset by, {Finder? from}) async {
  await tester.dragFrom(tester.getCenter(from ?? _count), by);
  await tester.pumpAndSettle();
}

double _opacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find.ancestor(of: _panel, matching: find.byType(Opacity)).first,
    )
    .opacity;

const _frame = Duration(milliseconds: 16);

/// A drag frame by frame, left as the finger lifts.
Future<void> _swipe(WidgetTester tester, Offset at, Offset by) async {
  final finger = await tester.startGesture(at);
  for (var i = 1; i <= 12; i++) {
    await finger.moveBy(by / 12, timeStamp: _frame * i);
    await tester.pump(_frame);
  }
  await finger.up(timeStamp: _frame * 13);
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(_frame);
  }
}

Future<void> _openList(LibraryHarness h, WidgetTester tester) async {
  h.selection.setExpanded(true);
  await h.settle(tester, rounds: 3);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a drag up or sideways while the row springs back leaves it '
      'going home', (tester) async {
    final (h, ids) = await _pick(tester);
    final place = tester.getRect(_panel);
    for (final by in [const Offset(60, 0), const Offset(0, -60)]) {
      final count = tester.getCenter(_count);
      await _swipe(tester, count, const Offset(0, 42));
      await _frames(tester, 4);
      expect(tester.getRect(_panel).top, greaterThan(place.top));
      // Still inside the row where it is now, below its resting middle.
      await _swipe(tester, count + const Offset(0, 20), by);
      await tester.pumpAndSettle();
      expect(tester.getRect(_panel), place);
      expect(h.selected.ids, ids);
    }
    await unmountApp(tester);
  });

  testWidgets('a closing list never fades the panel', (tester) async {
    final (h, _) = await _pick(tester);
    await _openList(h, tester);
    await _swipe(tester, tester.getCenter(_count), const Offset(0, 110));
    for (var i = 0; i < 16; i++) {
      await tester.pump(_frame);
      expect(_opacity(tester), 1);
    }
    await tester.pumpAndSettle();
    expect(h.selected.expanded, isFalse);
    await unmountApp(tester);
  });

  testWidgets('a list closed under the finger keeps the songs', (tester) async {
    final (h, ids) = await _pick(tester);
    await _openList(h, tester);
    final finger = await tester.startGesture(tester.getCenter(_count));
    await finger.moveBy(const Offset(0, 60));
    await tester.pump(_frame);
    h.selection.setExpanded(false);
    await tester.pump(_frame);
    await finger.up();
    await tester.pumpAndSettle();
    expect(h.selected.ids, ids);
    await unmountApp(tester);
  });

  testWidgets('the songs are dropped once the row is out of sight', (
    tester,
  ) async {
    final (h, ids) = await _pick(tester);
    await _swipe(tester, tester.getCenter(_count), const Offset(0, 60));
    expect(h.selected.ids, ids);
    await _frames(tester, 15);
    expect(h.selected.ids, isEmpty);
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('a row on its way out takes no new gesture', (tester) async {
    final (h, _) = await _pick(tester);
    final count = tester.getCenter(_count);
    for (final (by, cancelled) in [
      (const Offset(0, 30), false),
      (const Offset(30, 0), true),
    ]) {
      await _swipe(tester, count, const Offset(0, 49));
      // Before the next frame, so the row does not ignore touches yet.
      final again = await tester.startGesture(count + const Offset(0, 25));
      await again.moveBy(by);
      cancelled ? await again.cancel() : await again.up();
      await tester.pumpAndSettle();
      expect(h.selected.ids, isEmpty);
      await tester.tap(find.text('Undo'));
      await h.settle(tester);
      await tester.pumpAndSettle();
    }
    await unmountApp(tester);
  });

  testWidgets('Undo never replaces a newer pick', (tester) async {
    final (h, ids) = await _pick(tester);
    await _drag(tester, const Offset(0, 60));
    h.selection.toggle(ids.first);
    // Tapped before the SnackBar has had a frame to leave.
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(h.selected.ids, [ids.first]);
    await unmountApp(tester);
  });

  testWidgets('a new pick also drops the SnackBar still waiting its turn, and '
      'no other one', (tester) async {
    final (h, ids) = await _pick(tester);
    final context = tester.element(_panel);
    final messenger = ScaffoldMessenger.of(context);
    await _swipe(tester, tester.getCenter(_count), const Offset(0, 60));
    // Shown after the release, so it does not cover the row. Ours then waits
    // while this one leaves; another queues behind it.
    showAppSnackBar(context, 'Earlier');
    for (var i = 0; i < 60 && h.selected.ids.isNotEmpty; i++) {
      await tester.pump(_frame);
    }
    expect(h.selected.ids, isEmpty);
    messenger.showSnackBar(const SnackBar(content: Text('Later')));
    expect(find.text(_cleared), findsNothing);
    h.selection.toggle(ids.first);
    await tester.pumpAndSettle();
    expect(find.text(_cleared), findsNothing);
    expect(find.text('Later'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('one row follows the finger down, fades and comes back when not '
      'pulled far enough; up and sideways do nothing', (tester) async {
    final (h, ids) = await _pick(tester);
    final place = tester.getRect(_panel);
    final finger = await tester.startGesture(tester.getCenter(_count));
    await finger.moveBy(const Offset(0, 20));
    await finger.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(tester.getRect(_panel), place.shift(const Offset(0, 40)));
    expect(_opacity(tester), closeTo(1 - 40 / 120, 0.001));
    await finger.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(_panel), place);
    expect(h.selected.ids, ids);

    await _drag(tester, const Offset(0, -100));
    await _drag(tester, const Offset(150, 60));
    expect(tester.getRect(_panel), place);
    expect(h.selected.ids, ids);
    await unmountApp(tester);
  });

  testWidgets('pulled far enough, nothing is selected; Undo brings the songs '
      'back in their order', (tester) async {
    final (h, ids) = await _pick(tester);
    await _drag(tester, const Offset(0, 60));
    expect(h.selected.ids, isEmpty);
    expect(_panel, findsNothing);
    expect(find.text(_cleared), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await h.settle(tester);
    expect(h.selected.ids, ids);
    expect(tester.getRect(_panel).height, KSelectionPanel.headerHeight);
    expect(_opacity(tester), 1);
    await unmountApp(tester);
  });

  testWidgets('a short fast flick is enough', (tester) async {
    final (h, _) = await _pick(tester);
    await tester.flingFrom(tester.getCenter(_count), const Offset(0, 30), 1000);
    await tester.pumpAndSettle();
    expect(h.selected.ids, isEmpty);
    await unmountApp(tester);
  });

  testWidgets('a new pick takes the SnackBar away', (tester) async {
    final (h, ids) = await _pick(tester);
    await _drag(tester, const Offset(0, 60));
    expect(find.text(_cleared), findsOneWidget);
    h.selection.toggle(ids.first);
    // Not h.settle: its seconds would let the SnackBar time out by itself.
    await tester.pumpAndSettle();
    expect(find.text(_cleared), findsNothing);
    expect(h.selected.ids, [ids.first]);
    await unmountApp(tester);
  });

  testWidgets('the drag starts on a button too, and a tap still presses it', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final (h, _) = await _pick(tester, playback: playback);
    final play = byIconButton('Play all selected');
    await _drag(tester, const Offset(0, 40), from: play);
    expect(playback.calls, isEmpty);
    await tester.tap(play);
    await h.settle(tester);
    expect(playback.calls, isNotEmpty);
    await _drag(tester, const Offset(0, 60), from: play);
    expect(h.selected.ids, isEmpty);
    await unmountApp(tester);
  });

  testWidgets('an open list: a drag in the list leaves it open, one on the '
      'button row closes it and keeps the songs', (tester) async {
    final (h, ids) = await _pick(tester);
    h.selection.setExpanded(true);
    await h.settle(tester, rounds: 3);
    await tester.pumpAndSettle();
    final top = tester.getRect(_panel).top;
    await tester.drag(find.byType(SelectedSongRow).first, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(h.selected.expanded, isTrue);
    expect(tester.getRect(_panel).top, top);

    final finger = await tester.startGesture(tester.getCenter(_count));
    await finger.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(tester.getRect(_panel).top, top + 60);
    expect(_opacity(tester), 1);
    await finger.up();
    await h.settle(tester);
    await tester.pumpAndSettle();
    expect(h.selected.expanded, isFalse);
    expect(h.selected.ids, ids);
    expect(find.text(_cleared), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('reduced motion: nothing slides, the release acts at once', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final (h, _) = await _pick(tester);
    final place = tester.getRect(_panel);
    final finger = await tester.startGesture(tester.getCenter(_count));
    await finger.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(tester.getRect(_panel), place);
    await finger.up();
    expect(h.selected.ids, isEmpty);
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('the desktop bar takes no swipe', (tester) async {
    final (h, ids) = await _pick(tester, docked: false);
    await _drag(tester, const Offset(0, 100));
    expect(h.selected.ids, ids);
    await unmountApp(tester);
  });
}
