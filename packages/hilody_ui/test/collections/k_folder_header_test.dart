import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'package:hilody_ui/src/widgets/collections/k_folder_header_path.dart';

import '../support/host.dart';

Widget _header({
  String title = 'After Hours',
  String? parentPath = 'Music › Pop › The Weeknd',
  KFolderKind kind = KFolderKind.folder,
  KFolderHeaderPlace place = KFolderHeaderPlace.tab,
  VoidCallback? onUp,
  VoidCallback? onJump,
  double width = 360,
}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: width,
    child: KFolderHeader(
      title: title,
      parentPath: parentPath,
      kind: kind,
      place: place,
      onUp: onUp,
      onJump: onJump,
      semanticLabel: 'After Hours, in Music, Pop, The Weeknd',
      upHint: 'Go to parent folder',
      jumpLabel: 'Go to folder',
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  useWindow(tester, const Size(400, 800));
  await tester.pumpWidget(
    host(child, textScale: textScale, reduceMotion: reduceMotion),
  );
}

bool _ringShown(WidgetTester tester) => tester
    .widget<KFocusRing>(
      find.descendant(
        of: find.byType(KFolderHeader),
        matching: find.byType(KFocusRing),
      ),
    )
    .visible;

void main() {
  testWidgets('hover shows while focus highlights are off', (tester) async {
    final old = FocusManager.instance.highlightStrategy;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    addTearDown(() => FocusManager.instance.highlightStrategy = old);
    await _pump(tester, _header(onUp: () {}), reduceMotion: true);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('After Hours')));
    await tester.pump();
    await tester.pump();
    final icon = find.descendant(
      of: find.byType(KFolderHeader),
      matching: find.byType(Icon),
    );
    expect(
      tester.widget<Icon>(icon.first).color,
      Theme.of(tester.element(icon.first)).colorScheme.onSurface,
    );
  });

  testWidgets('tap goes up; the row has no fill', (tester) async {
    var up = 0;
    await _pump(tester, _header(onUp: () => up++));
    await tester.tap(find.text('After Hours'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(up, 1);
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets('top: not a button, tap does nothing', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _header());
    await tester.tap(find.text('After Hours'));
    await tester.pump();
    final node = tester.getSemantics(find.byType(KFolderHeader));
    expect(node.flagsCollection.isButton, isFalse);
    expect(node.label, 'After Hours, in Music, Pop, The Weeknd');
    handle.dispose();
  });

  testWidgets('with a parent it is one button node with the hint', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _header(onUp: () {}, onJump: () {}));
    expect(
      tester.getSemantics(find.byType(KFolderHeader)),
      isSemantics(
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
        label: 'After Hours, in Music, Pop, The Weeknd',
        tooltip: '',
      ),
    );
    handle.dispose();
  });

  testWidgets('long press, Shift+F10 and the custom action jump', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var jumps = 0;
    await _pump(tester, _header(onUp: () {}, onJump: () => jumps++));
    await tester.longPress(find.text('After Hours'));
    expect(jumps, 1);

    tester.binding.focusManager.primaryFocus?.unfocus();
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(jumps, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    expect(jumps, 3);

    final node = tester.getSemantics(find.byType(KFolderHeader));
    final actionId = node
        .getSemanticsData()
        .customSemanticsActionIds!
        .singleWhere(
          (id) => CustomSemanticsAction.getAction(id)!.label == 'Go to folder',
        );
    tester.semantics.performAction(
      find.semantics.byLabel('After Hours, in Music, Pop, The Weeknd'),
      SemanticsAction.customAction,
      args: actionId,
    );
    expect(jumps, 4);
    handle.dispose();
  });

  testWidgets('jump works at the top too', (tester) async {
    var jumps = 0;
    await _pump(tester, _header(onJump: () => jumps++));
    await tester.longPress(find.text('After Hours'));
    expect(jumps, 1);
  });

  testWidgets('Enter goes up; ring only for keyboard focus', (tester) async {
    var up = 0;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    await _pump(tester, _header(onUp: () => up++));
    await tester.tap(find.text('After Hours'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_ringShown(tester), isFalse);

    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ringShown(tester), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(up, 2);
  });

  testWidgets('without callbacks it takes no focus', (tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    await _pump(tester, _header());
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ringShown(tester), isFalse);
  });

  testWidgets('icon: kind at the top, folder-up with a parent', (tester) async {
    IconData iconOf() => tester
        .widget<Icon>(
          find.descendant(
            of: find.byType(KFolderHeader),
            matching: find.byType(Icon),
          ),
        )
        .icon!;
    final expected = {
      KFolderKind.folder: KIcons.folders,
      KFolderKind.usb: KIcons.folders,
      KFolderKind.sdCard: KIcons.sdCard,
      KFolderKind.cloud: KIcons.cloud,
    };
    for (final e in expected.entries) {
      await _pump(tester, _header(kind: e.key));
      expect(iconOf(), e.value, reason: '${e.key}');
    }
    await _pump(tester, _header(kind: KFolderKind.cloud, onUp: () {}));
    expect(iconOf(), KIcons.folderUp);
  });

  testWidgets('long parent path starts with … and keeps the last segment', (
    tester,
  ) async {
    const path =
        'Music › tải về từ máy tính cũ của gia đình › Bộ sưu tập không lời';
    await _pump(tester, _header(parentPath: path));
    final shown = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(KFolderHeaderPath),
            matching: find.byType(Text),
          ),
        )
        .single
        .data!;
    expect(shown.startsWith('…'), isTrue);
    expect(shown.endsWith('Bộ sưu tập không lời'), isTrue);
    expect(path.endsWith(shown.substring(1)), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('short path is shown whole', (tester) async {
    await _pump(tester, _header(width: 480));
    expect(find.text('Music › Pop › The Weeknd'), findsOneWidget);
  });

  testWidgets('200 % text grows the row without overflow', (tester) async {
    await _pump(
      tester,
      _header(
        title: 'Original Motion Picture Soundtrack Collection',
        onUp: () {},
      ),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    final h = tester.getSize(find.byType(KFolderHeader)).height;
    expect(h, greaterThan(56));
  });

  testWidgets('height is at least 56, one line is centred', (tester) async {
    await _pump(tester, _header(parentPath: null));
    final box = tester.getRect(find.byType(KFolderHeader));
    expect(box.height, greaterThanOrEqualTo(56));
    final title = tester.getRect(find.text('After Hours'));
    expect((title.center.dy - box.center.dy).abs(), lessThan(1));
  });

  testWidgets('reduced motion: press and hover leave no running animation', (
    tester,
  ) async {
    await _pump(tester, _header(onUp: () {}), reduceMotion: true);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('After Hours')));
    await tester.pump();
    final down = await tester.startGesture(
      tester.getCenter(find.text('After Hours')),
    );
    await down.up();
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('picker place has the narrower icon slot', (tester) async {
    await _pump(tester, _header());
    final tabX = tester.getTopLeft(find.text('After Hours')).dx;
    await _pump(tester, _header(place: KFolderHeaderPlace.picker));
    final pickerX = tester.getTopLeft(find.text('After Hours')).dx;
    expect(pickerX, lessThan(tabX));
  });
}
