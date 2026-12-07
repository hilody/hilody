import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'online_rows_finders.dart';
import 'online_rows_home.dart';
import 'online_rows_rig.dart';
import 'online_rows_shots.dart';

/// Album, playlist and artist pages loading, then loaded, in both number
/// styles: the plugin's answer is held, the skeleton is measured and
/// captured, the answer is let through, and the first row's text must start
/// where the skeleton's did (and the row be as big), so nothing jumps when
/// the page loads.
Future<void> loadingStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  const pages = [
    (OnlineCardKind.album, 'After Hours', 'Alone Again'),
    (OnlineCardKind.playlist, 'Today’s Top Hits', 'Blinding Lights'),
    (OnlineCardKind.artist, 'The Weeknd', 'Blinding Lights'),
  ];
  try {
    for (final style in KRowNumberStyle.values) {
      await rig.setStyle(style);
      for (final (kind, name, firstRow) in pages) {
        await _heldThenLoaded(
          tester,
          rig,
          shot,
          kind,
          '${kind.name}-held-${style.name}',
          name,
          firstRow,
        );
      }
    }
  } finally {
    // A failure must not leave the answer held for the next step.
    rig.script.gate = null;
    rig.style.value = KRowNumberStyle.onCover;
  }
}

Future<void> _heldThenLoaded(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
  OnlineCardKind kind,
  String id,
  String name,
  String firstRow,
) async {
  final tag = '${styleTag(rig)}${kind.name}';
  await waitForShelves(tester);
  final gate = rig.script.gate = Completer<void>();
  await rig.pushPage(kind, id, name);
  await waitUntil(
    tester,
    () => loadingRows.evaluate().isNotEmpty,
    'skeleton rows of the $tag page (the answer is held)',
  );
  await settleFor(tester, 400);
  expect(loadedRows, findsNothing, reason: '$tag: nothing loaded while held');
  final skeletonRow = loadingRows.first;
  final skeletonText = tester.getTopLeft(textBlockIn(skeletonRow).first);
  final skeletonSize = tester.getSize(skeletonRow);
  await shot('$tag-loading');

  gate.complete();
  rig.script.gate = null;
  await waitUntil(
    tester,
    () =>
        loadingRows.evaluate().isEmpty &&
        mediaCard(firstRow).evaluate().isNotEmpty,
    'the $tag page to show "$firstRow" in place of the skeleton',
  );
  await settleFor(tester, 600);
  final row = mediaCard(firstRow).first;
  final loadedText = tester.getTopLeft(textBlockIn(row).first);
  expect(
    loadedText.dx,
    closeTo(skeletonText.dx, 0.5),
    reason:
        '$tag: the text of the first row starts at ${loadedText.dx}, '
        'the skeleton at ${skeletonText.dx}',
  );
  final loadedSize = tester.getSize(row);
  expect(
    loadedSize.height,
    closeTo(skeletonSize.height, 0.5),
    reason: '$tag: a loaded row is as high as a skeleton row',
  );
  expect(
    loadedSize.width,
    closeTo(skeletonSize.width, 0.5),
    reason: '$tag: a loaded row is as wide as a skeleton row',
  );
  // The top moves with whatever the page puts above its rows (a heading on
  // the artist page): reported, not asserted.
  debugPrint(
    'ROWS-ONLINE $tag first row y: skeleton ${skeletonText.dy}, '
    'loaded ${loadedText.dy}',
  );
  await shot('$tag-loaded');
  expectNoErrors(tester, 'the $tag page loading');
  await rig.popPage();
}
