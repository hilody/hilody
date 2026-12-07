import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/play_pause_button.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_seek_controls.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../playback/support/ui_host.dart';

/// Semantics nodes with a tap action whose area meets [area] (global).
List<SemanticsNode> _tappableIn(WidgetTester tester, Rect area) {
  final found = <SemanticsNode>[];
  void walk(SemanticsNode node, Matrix4 parent) {
    final matrix = node.transform == null
        ? parent
        : (parent.clone()..multiply(node.transform!));
    final rect = MatrixUtils.transformRect(matrix, node.rect);
    if (node.getSemanticsData().hasAction(SemanticsAction.tap) &&
        rect.overlaps(area)) {
      found.add(node);
    }
    node.visitChildren((child) {
      walk(child, matrix);
      return true;
    });
  }

  walk(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
    Matrix4.identity(),
  );
  return found;
}

/// What a tap or a drag around the time row above the play disc does, on a
/// screen whose seek band sits right above it (duration already loaded).
///
/// - The strip covers exactly the time row plus the gap under it, as wide as
///   the disc, and none of the band.
/// - A tap anywhere in the strip plays / pauses and never seeks.
/// - A tap anywhere on the band, its lowest edge included, seeks and does not
///   toggle playback.
/// - A tap on a time or on the format line outside the strip does nothing.
/// - A drag that starts in the strip does nothing: it is not part of the band.
/// - The strip adds no tap semantics over the time row.
///
/// [within] limits the search to one screen (the lyrics screen sits over the
/// page, which has a strip of its own).
Future<void> checkPlayStrip(
  WidgetTester tester,
  UiHost host, {
  Finder? within,
}) async {
  Finder scoped(Finder f) =>
      within == null ? f : find.descendant(of: within, matching: f);
  final strip = tester.getRect(
    scoped(find.byKey(NowPlayingSeekControls.stripKey)),
  );
  final band = tester.getRect(scoped(find.byType(NowPlayingSeekSlot)));
  final timeRow = tester.getRect(scoped(find.byType(KTimeRow)));
  final disc = tester.getRect(scoped(find.byType(PlayPauseButton)));

  expect(strip.top, timeRow.top, reason: 'the strip starts at the time row');
  expect(strip.bottom, disc.top, reason: 'and ends at the controls');
  expect(strip.top, band.bottom, reason: 'it takes none of the band');
  expect(strip.height, timeRow.height + nowPlayingTimeControlsGap);
  expect(strip.width, disc.width, reason: 'it is as wide as the disc');
  expect(strip.center.dx, closeTo(disc.center.dx, 0.01));

  Iterable<String> seeks() =>
      host.h.engine.commands.where((c) => c.startsWith('seek:'));
  Iterable<String> toggles() =>
      host.h.engine.commands.where((c) => c == 'play' || c == 'pause');

  Future<void> tapAt(Offset at) async {
    host.h.engine.commands.clear();
    await tester.runAsync(() async {
      await tester.tapAt(at);
      await host.h.settle();
    });
    await tester.pump();
  }

  for (final (name, at) in [
    ('top edge', strip.topCenter + const Offset(0, 1)),
    ('time row', Offset(strip.center.dx, timeRow.center.dy)),
    ('gap above the disc', Offset(strip.center.dx, strip.bottom - 2)),
    ('left edge', Offset(strip.left + 1, strip.center.dy)),
    ('right edge', Offset(strip.right - 1, strip.center.dy)),
  ]) {
    await tapAt(at);
    expect(seeks(), isEmpty, reason: 'tap on the strip, $name');
    expect(toggles(), isNotEmpty, reason: 'tap on the strip, $name');
  }

  for (final (name, at) in [
    ('middle', band.center),
    ('lowest edge', Offset(strip.center.dx, band.bottom - 1)),
    ('left of the strip', Offset(band.left + 40, band.bottom - 1)),
  ]) {
    await tapAt(at);
    expect(seeks(), isNotEmpty, reason: 'tap on the band, $name, seeks');
    expect(toggles(), isEmpty, reason: 'tap on the band, $name, no toggle');
  }

  for (final (name, at) in [
    ('the elapsed time', Offset(timeRow.left + 4, timeRow.center.dy)),
    ('the total', Offset(timeRow.right - 4, timeRow.center.dy)),
    ('next to the strip', Offset(strip.left - 6, strip.center.dy)),
  ]) {
    await tapAt(at);
    expect(seeks(), isEmpty, reason: 'tap on $name');
    expect(toggles(), isEmpty, reason: 'tap on $name');
  }

  host.h.engine.commands.clear();
  final g = await tester.startGesture(strip.center);
  await g.moveBy(const Offset(40, 0));
  await g.moveBy(const Offset(40, 0));
  await tester.pump();
  await tester.runAsync(() async {
    await g.up();
    await host.h.settle();
  });
  await tester.pumpAndSettle();
  expect(seeks(), isEmpty, reason: 'a drag from the strip does not scrub');
  expect(toggles(), isEmpty, reason: 'a drag from the strip does not toggle');

  final handle = tester.ensureSemantics();
  await tester.pump();
  expect(
    _tappableIn(tester, strip.deflate(1)),
    isEmpty,
    reason: 'the strip leaves the time row to the screen reader',
  );
  handle.dispose();
}
