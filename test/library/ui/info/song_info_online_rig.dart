import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'song_info_fixtures.dart';
import 'song_info_harness.dart';
import 'song_info_online_support.dart';

/// The two widths every row is proved at.
const phoneSize = Size(412, 3200);
const desktopSize = Size(1440, 2600);
const shells = [('phone', phoneSize), ('desktop', desktopSize)];

/// The info route of an online song, open, with its source, its facts and its
/// link opener in the hands of the test.
class OnlineRig {
  OnlineRig(this.h, this.container, this.opener, this.tester);

  final InfoHarness h;
  final ProviderContainer container;
  final FakeLinkOpener opener;
  final WidgetTester tester;

  void sources(RemoteSources next) =>
      container.read(testSourcesProvider.notifier).set(next);

  void facts(OnlineSongLinks next) =>
      container.read(testLinksProvider.notifier).set(next);

  /// Emits new details to the open page.
  Future<void> emit(SongDetails next) async {
    h.details.add(next);
    await tester.pump();
    await tester.pump();
  }
}

/// Opens the info of an online song. The state of the source and the facts of
/// the port are set before the page opens.
Future<OnlineRig> openOnline(
  WidgetTester tester, {
  Size size = phoneSize,
  SongDetails? details,
  RemoteSources? sources,
  OnlineSongLinks? facts,
  double textScale = 1,
  bool routed = false,
  bool viaKeyboard = false,
}) async {
  final opener = FakeLinkOpener();
  final h = await pumpInfo(
    tester,
    size: size,
    textScale: textScale,
    openIt: false,
    routed: routed,
    viaKeyboard: viaKeyboard,
    overrides: onlineInfoOverrides(opener),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.text('open')),
    listen: false,
  );
  final rig = OnlineRig(h, container, opener, tester);
  if (sources != null) rig.sources(sources);
  rig.facts(facts ?? linkedFacts());
  await tester.tap(find.text('open'));
  await tester.pump();
  h.details.add(details ?? onlineDetails());
  await tester.pump();
  // A page's way in starts at its first moving frame.
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(const Duration(milliseconds: 300));
  return rig;
}

/// Moves a mouse over [finder] so the row shows its hover button.
Future<void> hover(WidgetTester tester, Finder finder) async {
  final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: Offset.zero);
  addTearDown(g.removePointer);
  await g.moveTo(tester.getCenter(finder));
  await tester.pump();
}

/// What has the keyboard focus, named for the test: a button by its tooltip,
/// a link by its text, anything else `other`, nothing `none`.
String focusName() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return 'none';
  final button = context.findAncestorWidgetOfExactType<KIconButton>();
  if (button != null) return button.tooltip;
  final link = context.findAncestorWidgetOfExactType<KTextLink>();
  if (link != null) return 'link ${link.text}';
  return 'other';
}

/// The KInfoGroup titled [title].
Finder infoGroup(String title) => find.byWidgetPredicate(
  (w) => w is KInfoGroup && w.title == title,
  description: 'group "$title"',
);

/// The text of a row's [label] inside the group [title], for "is this row
/// there".
Finder rowLabel(String title, String label) =>
    find.descendant(of: infoGroup(title), matching: find.text(label));

/// A mouse tap (a click) on [finder].
Future<void> click(WidgetTester tester, Finder finder) =>
    tester.tap(finder, kind: PointerDeviceKind.mouse);
