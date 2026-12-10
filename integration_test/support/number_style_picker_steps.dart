import 'dart:ui' show Tristate;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/screens/settings/settings_routes.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'library_rows_rig.dart';
import 'library_rows_scroll.dart';

/// The words of a number style, as the row and the cards say them.
String numberStyleName(AppLocalizations l10n, KRowNumberStyle style) =>
    switch (style) {
      KRowNumberStyle.onCover => l10n.settingsLibraryNumberStyleOnCover,
      KRowNumberStyle.column => l10n.settingsLibraryNumberStyleColumn,
    };

/// The "Number style" row of Settings > Library.
Finder numberStyleRow(RowsRig r) => find.ancestor(
  of: find.text(r.l10n.settingsLibraryNumberStyle),
  matching: find.byType(SetupValueRow),
);

/// The card of [style] in the open picker.
Finder styleCard(RowsRig r, KRowNumberStyle style) => find
    .ancestor(
      of: find.text(numberStyleName(r.l10n, style)),
      matching: find.byType(KSeekStyleCard),
    )
    .first;

Finder _caption(RowsRig r) =>
    find.text(r.l10n.settingsLibraryNumberStyleCaption);

/// The smallest part of the tree that holds the caption and the cards: the
/// picker itself, so icons elsewhere on the settings page do not count.
Finder _picker(RowsRig r) {
  Element? root;
  _caption(r).evaluate().single.visitAncestorElements((e) {
    final cards = find.descendant(
      of: find.byElementPredicate((x) => identical(x, e)),
      matching: find.byType(KSeekStyleCard),
    );
    if (cards.evaluate().isEmpty) return true;
    root = e;
    return false;
  });
  expect(root, isNotNull, reason: 'the picker holds its caption and cards');
  return find.byElementPredicate((e) => identical(e, root));
}

bool _selected(RowsRig r, KRowNumberStyle style) =>
    r.tester.getSemantics(styleCard(r, style)).flagsCollection.isSelected ==
    Tristate.isTrue;

/// Opens Settings > Library and brings the row into view.
Future<void> showNumberStyleRow(RowsRig r) async {
  await r.go(SettingsPaths.library);
  final title = find.text(r.l10n.settingsLibraryNumberStyle);
  await r.app.pumpUntil(
    () =>
        title.evaluate().isNotEmpty || r.listScrollable().evaluate().isNotEmpty,
    what: 'the Library settings page',
  );
  if (title.evaluate().isEmpty) {
    await scrollTo(r.tester, title, r.listScrollable());
  }
  await Scrollable.ensureVisible(r.tester.element(title));
  await r.settle();
}

/// The row under the language source row and above the folders switch, with
/// the style in use as its value.
Future<void> expectRow(RowsRig r, KRowNumberStyle style) async {
  final l10n = r.l10n;
  final dy = r.tester.getTopLeft;
  expect(
    dy(find.text(l10n.settingsLibraryNumberStyle)).dy,
    greaterThan(dy(find.text(l10n.settingsLibraryLanguageSource)).dy),
    reason: 'the row follows the language source row',
  );
  expect(
    dy(find.text(l10n.settingsLibraryNumberStyle)).dy,
    lessThan(dy(find.text(l10n.settingsLibraryMergeFolders)).dy),
    reason: 'the row is above the folders switch',
  );
  expect(
    find.descendant(
      of: numberStyleRow(r),
      matching: find.text(numberStyleName(l10n, style)),
    ),
    findsOneWidget,
    reason: 'the value line names the style in use',
  );
}

Future<void> openPicker(RowsRig r) async {
  await r.tester.tap(numberStyleRow(r));
  await r.app.pumpUntil(
    () => _caption(r).evaluate().isNotEmpty,
    what: 'the number style picker',
  );
  await r.settle();
}

/// Esc closes the picker without choosing.
Future<void> closePicker(RowsRig r) async {
  await r.tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await r.app.pumpUntil(
    () => _caption(r).evaluate().isEmpty,
    what: 'the picker to close',
  );
  await r.settle();
}

/// Taps the card of [style]: chooses it and closes the picker.
Future<void> chooseByCard(RowsRig r, KRowNumberStyle style) async {
  await r.tester.tap(styleCard(r, style));
  await r.app.pumpUntil(
    () => _caption(r).evaluate().isEmpty,
    what: 'the picker to close after the tap',
  );
  await r.settle();
}

/// What the cards looked like, to compare 100 % with 200 % text.
typedef PickerLook = ({double cardHeight, bool oneColumn});

/// The open picker, with [chosen] selected: caption, two cards, no gear,
/// bars on row 2 of both pictures while nothing plays, the tick, and (when
/// [panelWidth] is set) the width of the desktop panel.
Future<PickerLook> expectPicker(
  RowsRig r,
  KRowNumberStyle chosen, {
  double? panelWidth,
}) async {
  final l10n = r.l10n;
  expect(_caption(r), findsOneWidget, reason: 'the visible caption');
  expect(find.byType(KSeekStyleCard), findsNWidgets(2));
  final picker = _picker(r);
  expect(
    find.descendant(of: picker, matching: find.byIcon(KIcons.customise)),
    findsNothing,
    reason: 'no gear',
  );
  expect(
    find.descendant(of: picker, matching: find.byIcon(KIcons.help)),
    findsNothing,
    reason: 'no hint icon',
  );
  for (final style in KRowNumberStyle.values) {
    expect(
      _selected(r, style),
      style == chosen,
      reason: '${style.name} selected state',
    );
    final card = styleCard(r, style);
    final bars = find.descendant(
      of: card,
      matching: find.byType(KEqualizerIcon),
    );
    expect(bars, findsOneWidget, reason: '${style.name}: one playing mark');
    expect(
      r.tester.widget<KEqualizerIcon>(bars).mark,
      KPlayMark.playing,
      reason: '${style.name}: bars although nothing plays',
    );
    // The card draws its own style, and only the "Too Late" row plays.
    expect(
      find.descendant(of: card, matching: find.byType(KCover)),
      findsNWidgets(style == KRowNumberStyle.onCover ? 3 : 0),
      reason: '${style.name}: covers',
    );
    final playing = r.tester.getRect(
      find.ancestor(
        of: find.descendant(of: card, matching: find.text('Too Late')),
        matching: find.byType(KMiniMediaRow),
      ),
    );
    expect(
      playing.contains(r.tester.getCenter(bars)),
      isTrue,
      reason: '${style.name}: the bars are in the "Too Late" row',
    );
    // Tick: 18, at the bottom end of the card.
    final tick = find.descendant(of: card, matching: find.byType(KCheckMark));
    expect(tick, findsOneWidget, reason: '${style.name}: one choice mark');
    expect(r.tester.getSize(tick).width, closeTo(18, 0.5));
    final box = r.tester.getRect(card);
    final at = r.tester.getCenter(tick);
    expect(at.dx, greaterThan(box.center.dx), reason: 'tick at the end');
    expect(at.dy, greaterThan(box.center.dy), reason: 'tick at the bottom');
    expect(
      find.descendant(
        of: card,
        matching: find.text(numberStyleName(l10n, style)),
      ),
      findsOneWidget,
    );
  }
  if (panelWidth != null) {
    final panel = find
        .ancestor(of: _caption(r), matching: find.byType(SingleChildScrollView))
        .first;
    expect(r.tester.getSize(panel).width, panelWidth, reason: 'panel width');
  }
  final a = r.tester.getRect(styleCard(r, KRowNumberStyle.onCover));
  final b = r.tester.getRect(styleCard(r, KRowNumberStyle.column));
  return (cardHeight: a.height, oneColumn: (a.left - b.left).abs() < 1);
}

/// The arrow keys move focus from card to card and never close the picker or
/// change the value.
Future<void> expectArrowsKeepOpen(RowsRig r, KRowNumberStyle chosen) async {
  String? focused() => FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<KSeekStyleCard>()
      ?.title;
  final seen = <String?>{};
  for (final key in [
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowUp,
  ]) {
    await r.tester.sendKeyEvent(key);
    await r.tester.pump(const Duration(milliseconds: 100));
    expect(
      _caption(r),
      findsOneWidget,
      reason: '${key.keyLabel} keeps it open',
    );
    seen.add(focused());
  }
  expect(seen.contains(null), isFalse, reason: 'focus stays on a card');
  expect(
    seen.length,
    2,
    reason: 'the arrows reach both cards: ${seen.join(' / ')}',
  );
  expect(_selected(r, chosen), isTrue, reason: 'the value did not change');
  expect(r.container.read(numberStyleProvider), chosen);
}
