import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:material_ui/material_ui.dart';

import 'online_detail_rig.dart';
import 'online_detail_runner.dart';
import 'online_detail_steps.dart';
import 'online_detail_walk.dart';

/// Every whole-page state of the album page, and the artist page where the
/// state has a page of its own, each as a screenshot.
Future<void> detailStates(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  // The skeleton stays while the first call waits.
  final gate = Completer<void>();
  final held = DetailShots(tester, shell, b);
  final rig = await openDetailRig(
    tester,
    shell,
    b,
    variant: DetailVariant.held,
    gate: gate,
  );
  await pushDetail(tester, rig, OnlineCardKind.album, 'alb-0', 'After Hours');
  await pumpFor(tester, 800);
  await held('30-skeleton-album');
  gate.complete();
  await pumpFor(tester, 600);

  Future<void> state(
    String name,
    DetailVariant v, {
    bool artist = false,
    List<String> missing = const [],
  }) => detailState(
    tester,
    shell,
    b,
    name,
    v,
    artist: artist,
    configMissing: missing,
  );
  await state('31-offline', DetailVariant.offline);
  await state('32-server-down', DetailVariant.serverDown);
  await state('33-gone', DetailVariant.gone);
  await state('34-gone-artist', DetailVariant.gone, artist: true);
  await state('35-rate-limited', DetailVariant.rateLimited);
  await state('36-busy', DetailVariant.busy);
  await state('37-empty', DetailVariant.empty);
  await state('38-empty-artist', DetailVariant.empty, artist: true);
  await state(
    '39-needs-config',
    DetailVariant.normal,
    missing: const ['API key'],
  );
  await state('40-artist', DetailVariant.normal, artist: true);
}

/// The 500-row album scrolled to its end, and its paging footer while the
/// next page loads and after it failed.
Future<void> detailPaging(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = DetailShots(tester, shell, b);
  final rig = await openDetailRig(
    tester,
    shell,
    b,
    variant: DetailVariant.paged,
  );
  await pushDetail(
    tester,
    rig,
    OnlineCardKind.album,
    'pg',
    'Greatest Hits Live',
  );
  await pumpUntilFound(tester, find.text('Alone Again').first);
  await pumpFor(tester, 600);
  await shot('50-paged-top');
  // Scroll until the last of the 500 rows is on screen.
  final last = find.text('In Your Eyes (35)');
  for (var i = 0; i < 60 && last.evaluate().isEmpty; i++) {
    await scrollPage(tester, -6000);
  }
  await scrollPage(tester, -6000);
  expect(rig.script.pagesAsked, hasLength(5));
  expect(last, findsOneWidget);
  await shot('51-paged-end');

  // The footer while a page loads and after it failed.
  for (final (variant, name) in [
    (DetailVariant.pagedHeld, '52-footer-loading'),
    (DetailVariant.pagedRateLimited, '53-footer-rate-limited'),
    (DetailVariant.pagedServerDown, '54-footer-failed'),
  ]) {
    final gate = Completer<void>();
    final r = await openDetailRig(
      tester,
      shell,
      b,
      variant: variant,
      gate: gate,
    );
    await pushDetail(
      tester,
      r,
      OnlineCardKind.album,
      'pg',
      'Greatest Hits Live',
    );
    await pumpUntilFound(tester, find.text('Alone Again').first);
    for (var i = 0; i < 6; i++) {
      await scrollPage(tester, -6000);
    }
    if (variant != DetailVariant.pagedHeld) gate.complete();
    await pumpFor(tester, 900);
    await shot(name);
    if (!gate.isCompleted) gate.complete();
  }
}

/// The paged save dialog: progress, unknown total, over the cap, a 429 and a
/// server failure, then cancel and the finished save.
Future<void> detailSaveDialog(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = DetailShots(tester, shell, b);

  Future<DetailRig> open(DetailVariant v, Completer<void> gate) async {
    final rig = await openDetailRig(tester, shell, b, variant: v, gate: gate);
    await pushDetail(
      tester,
      rig,
      OnlineCardKind.album,
      'pg',
      'Greatest Hits Live',
    );
    await pumpUntilFound(tester, find.text('Alone Again').first);
    await pumpFor(tester, 500);
    await openPageMenu(tester);
    await tester.tap(find.text(l10n.libraryMenuAdvanced));
    await pumpFor(tester, 600);
    await tester.tap(find.text(l10n.onlineSaveAsNewPlaylist));
    await pumpFor(tester, 900);
    return rig;
  }

  for (final (v, name) in [
    (DetailVariant.pagedHeld, '60-save-progress'),
    (DetailVariant.pagedNoTotal, '61-save-unknown-total'),
    (DetailVariant.pagedBig, '62-save-over-cap'),
  ]) {
    final gate = Completer<void>();
    final rig = await open(v, gate);
    expect(find.text(l10n.onlineSaveCancel), findsOneWidget);
    await shot(name);
    // Huỷ saves nothing.
    await tester.tap(find.text(l10n.onlineSaveCancel));
    await pumpFor(tester, 600);
    expect(rig.saver.saved, isEmpty);
    if (v == DetailVariant.pagedHeld) await shot('63-save-cancelled');
    gate.complete();
    await pumpFor(tester, 300);
  }

  for (final (v, name) in [
    (DetailVariant.pagedRateLimited, '64-save-error-429'),
    (DetailVariant.pagedServerDown, '65-save-error-other'),
  ]) {
    final gate = Completer<void>()..complete();
    final rig = await open(v, gate);
    await pumpUntilFound(tester, find.text(l10n.onlineSaveClose));
    await shot(name);
    await tester.tap(find.text(l10n.onlineSaveClose));
    await pumpFor(tester, 600);
    expect(rig.saver.saved, isEmpty);
  }

  // A complete run saves once and offers the undo.
  final gate = Completer<void>()..complete();
  final rig = await open(DetailVariant.paged, gate);
  await pumpUntilFound(tester, find.text(l10n.libraryMenuUndo));
  expect(rig.saver.saved, hasLength(1));
  expect(rig.saver.saved.single.ids, hasLength(500));
  await shot('66-save-done');
}

/// The album and artist pages at 200 % text: the hero, rows and buttons must
/// stay on screen.
Future<void> detailLargeText(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  await detailState(
    tester,
    shell,
    b,
    '70-album-200',
    DetailVariant.normal,
    textScale: 2,
  );
  await detailState(
    tester,
    shell,
    b,
    '71-artist-200',
    DetailVariant.normal,
    artist: true,
    textScale: 2,
  );
}
